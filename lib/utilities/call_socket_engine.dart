import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;

import '../common/config.dart' as config;
import 'call_switch.dart';

export 'call_switch.dart' show socketCallsEnabled;
import 'call_engine.dart';
import 'call_diagnostics.dart';
import 'call_socket.dart';
import 'chat_socket.dart' show chatPush;
import 'functions.dart' show getSharedPref;
import 'live_mesh_rtc.dart';
import 'live_socket.dart';

/// [CallEngine] on the site's own server: offer, answer and ICE over the socket, media
/// straight between the two phones, no Agora anywhere.
///
/// It is the app's half of what alsrori-rtc.js already does on the website, and it sits
/// behind the same interface the call screens were built against, so nothing in the
/// screens changes.
///
/// Kept behind [socketCallsEnabled] until a real two-phone call is proven: the signalling
/// is tested against the server code, the media is not, and a call that connects and
/// carries no picture is worse than the Agora path it replaces.
/// The ICE servers a call is offered, asked from the site exactly the way the site's own page
/// asks for them.
///
/// The endpoint is `includes/ajax/chat/rtc_ice.php`, the one the site's home page fetches into
/// `window.ALR_RTC_ICE`. It answers `{"ice":[{"urls": ...}, ...]}` and it is where the TURN
/// credential lives, so a call gets a relay when the two networks need one. It sits on the site
/// root rather than under /apis/php, so the request carries `X-Requested-With` and the app's own
/// `x-auth-token`, the same way the realtime token is minted.
/// What the site answers with: the servers, and how long its credential lasts when it says so.
typedef CallIceAnswer = ({List<Map<String, dynamic>> servers, int? ttl});

Future<CallIceAnswer> Function() fetchCallIceServers = fetchSiteIceServers;

/// What a call falls back to when the endpoint cannot be reached: the public STUN list the site
/// ships on every page. That connects on one network and can fail across NAT, which is why it is
/// a fallback and never the answer.
const List<Map<String, dynamic>> callIceFallback = <Map<String, dynamic>>[
  {'urls': 'stun:stun.l.google.com:19302'},
  {'urls': 'stun:stun1.l.google.com:19302'},
  {'urls': 'stun:stun.cloudflare.com:3478'},
];

/// The first lines of the in-app log, newest last. A call that rings and carries nothing has to
/// say why on the phone itself, because nobody is holding a console.
final ValueNotifier<List<String>> callDiagnostics = ValueNotifier<List<String>>(<String>[]);

/// True once a call has lost its connection for good, so the screen can say the call dropped
/// rather than the ordinary end. Set by the engine's log, cleared when the next call starts.
final ValueNotifier<bool> callDropped = ValueNotifier<bool>(false);

/// Keep the last [limit] lines, so a long call cannot grow the log without end.
void noteCallDiagnostic(String line, {int limit = 12}) {
  if (line == 'ice: gave up') callDropped.value = true;
  final next = List<String>.from(callDiagnostics.value)..add(line);
  callDiagnostics.value = next.length > limit ? next.sublist(next.length - limit) : next;
}

/// Read the site's answer. Accepts `{ice: [...]}` or `{data: {ice: [...]}}`, keeps the entries
/// that carry a `urls` value, and drops anything else rather than handing WebRTC a broken list.
List<Map<String, dynamic>> parseIceServers(Object? body) {
  Object? list;
  if (body is Map) {
    final map = Map<String, dynamic>.from(body);
    final data = map['data'];
    list = map['ice'] ?? (data is Map ? data['ice'] : null);
  } else if (body is List) {
    list = body;
  }
  if (list is! List) return const <Map<String, dynamic>>[];
  final servers = <Map<String, dynamic>>[];
  for (final entry in list) {
    if (entry is! Map) continue;
    final server = Map<String, dynamic>.from(entry);
    final urls = server['urls'];
    if (urls is String && urls.trim().isNotEmpty) {
      servers.add(server);
    } else if (urls is List && urls.whereType<String>().isNotEmpty) {
      servers.add(server);
    }
  }
  return servers;
}

/// One line for the log: how many servers arrived and whether any of them is a relay. A STUN
/// only answer is the difference between "the call may connect" and "the call may connect across
/// a phone network", so it is stated, not implied.
String describeIceServers(List<Map<String, dynamic>> servers) {
  final urls = <String>[];
  for (final server in servers) {
    final value = server['urls'];
    if (value is String) urls.add(value);
    if (value is List) urls.addAll(value.whereType<String>());
  }
  final turn = urls.where((u) => u.toLowerCase().startsWith('turn:')).length;
  return '${servers.length} servers, turn: ${turn > 0 ? 'yes ($turn)' : 'no'}';
}

/// Ask the site for the ICE list. Throws when it will not answer; the caller decides what a call
/// does about that.
Future<CallIceAnswer> fetchSiteIceServers() async {
  final client = HttpClient();
  try {
    final uri = Uri.parse('${config.apiURL}/includes/ajax/chat/rtc_ice.php');
    final req = await client.getUrl(uri);
    req.headers.set('X-Requested-With', 'XMLHttpRequest');
    req.headers.set('Accept', 'application/json');
    final auth = await getSharedPref('x-auth-token') ?? '';
    if (auth.isNotEmpty) req.headers.set('x-auth-token', auth);
    final res = await req.close();
    final body = await res.transform(utf8.decoder).join();
    if (res.statusCode != 200) {
      throw StateError('the site refused the ICE list (${res.statusCode})');
    }
    final decoded = jsonDecode(body);
    final servers = parseIceServers(decoded);
    if (servers.isEmpty) throw StateError('the ICE list came back empty');
    return (servers: servers, ttl: parseIceTtl(decoded));
  } finally {
    client.close(force: true);
  }
}

/// How long the site says its credential lasts, in seconds, when it says so at all.
///
/// A TURN credential expires; an ICE list that stops being valid mid-call is a call that cannot
/// recover, so the lifetime is read here and written into the log rather than assumed. Anything
/// that is not a plain number of seconds is treated as unstated instead of guessed.
int? parseIceTtl(Object? body) {
  Object? value;
  if (body is Map) {
    final map = Map<String, dynamic>.from(body);
    final data = map['data'];
    value = map['ttl'] ?? map['expires_in'] ?? map['expiresIn'];
    if (value == null && data is Map) {
      value = data['ttl'] ?? data['expires_in'] ?? data['expiresIn'];
    }
  }
  if (value is int) return value;
  final text = '${value ?? ''}'.trim();
  return text.isEmpty ? null : int.tryParse(text);
}

class SocketCallEngine implements CallEngine {
  SocketCallEngine({LiveSocket? socket}) : _socket = socket;

  final LiveSocket? _socket;

  SocketCall? _call;
  rtc.MediaStream? _media;
  rtc.RTCVideoRenderer? _localRenderer;
  rtc.RTCVideoRenderer? _remoteRenderer;

  /// The far side's media, kept as it arrived. The renderer is built lazily when the screen first
  /// draws the remote view, which can be after the stream lands; without keeping it the stream was
  /// dropped and the call showed each side only itself.
  rtc.MediaStream? _remoteStream;
  final _remotePresent = ValueNotifier<bool>(false);
  /* the socket engine carries one video track, so a remote stream that arrived is a picture that
     is arriving: the same flag the Agora engine reports from its video state */
  final _remoteVideo = ValueNotifier<bool>(false);

  /// The socket's own state, in the same words the Agora engine uses: `connected` once the call is
  /// up, `failed` when it drops. The screen reads one thing whichever engine is running.
  final ValueNotifier<String> _connection = ValueNotifier<String>('connecting');

  @override
  ValueListenable<String> get connection => _connection;
  bool _video = true;

  @override
  Future<void> join({
    required String appId,
    required String channel,
    required String token,
    required String uid,
    required bool video,
    String peerUid = '',
    String callId = '',
    bool incoming = false,
    /* Agora's own fields: the socket call is addressed by its id and the person at the other end,
       and the app id means nothing on this path */
    String ticketApp = '',
    String appKeys = '',
  }) async {
    _video = video;
    if (peerUid.isEmpty) {
      throw StateError('a socket call needs the other person');
    }
    final socket = _socket ?? chatPush?.socket ?? LiveSocket();
    /* the socket's own lines (the URL it opened, the server's hello, why it ended) go into the
       same log the call screen shows, so the phone can answer "did we even reach the server" */
    socket.onLog ??= noteCallDiagnostic;
    /* the call's own room, the one the API answered with: a socket in any other room never meets
       the site's page, and the media has nowhere to go */
    final room = channel.isEmpty ? '' : channel;
    await socket.connect(room: room.isEmpty ? null : room);
    if (room.isNotEmpty) socket.send('join', {'room': room});
    final ice = await _iceServers();
    final turnCount = ice.where((server) {
      final urls = server['urls'];
      final list = urls is List ? urls.whereType<String>() : <String>['$urls'];
      return list.any((u) => u.toLowerCase().startsWith('turn:') || u.toLowerCase().startsWith('turns:'));
    }).length;
    /* a fresh record for this call: every number the panel shows starts at nothing */
    callDiagStart(
      callId: callId,
      room: room,
      peer: peerUid,
      /* open means the server greeted this socket, not merely that a local socket object exists:
         a socket the far end never answered cannot be reached by the other person */
      socketOpen: socket.isOpen && socket.greeted,
      socketUrl: socket.urlOpened,
      socketClose: socket.closeInfo,
    );
    callDiagUpdate(iceServers: ice.length, turnServers: turnCount);
    callDropped.value = false;
    noteCallDiagnostic('call ${callId.isEmpty ? '?' : callId} to ${peerUid.isEmpty ? '?' : peerUid}');
    final states = StreamController<String>.broadcast();
    late SocketCall call;
    call = SocketCall(
      socket: socket,
      peerFactory: rtcPeerFactory,
      getMedia: _getMedia,
      iceServers: ice,
      log: noteCallDiagnostic,
      peerStates: states.stream,
      onPeerReady: (peer) {
        /* the plugin's connection state drives the grace window and the ICE restart inside the
           signalling, which is where the socket also lives */
        if (peer is RtcLivePeer) {
          peer.onConnectionState(states.add);
          /* and the connection as a whole is what the screen reports: ICE can read connected on a
             pair that never carries a packet, and that is exactly the case that looked like a
             working call with no picture */
          peer.onPeerConnectionState((state) {
            callDiagUpdate(connectionState: state);
            noteCallDiagnostic('connection: $state');
          });
        }
      },
      restartOffer: () async {
        final peer = call.peer;
        if (peer is RtcLivePeer) return peer.restartIceOffer();
        throw StateError('this peer cannot restart ICE');
      },
      onLocalCandidate: (candidate) {
        /* a relay candidate is the proof the TURN credential is doing something: without one the
           media is going straight between the two phones or not at all */
        final line = '${candidate['candidate'] ?? ''}';
        if (line.contains(' typ relay') && !_relaySeen) {
          _relaySeen = true;
          noteCallDiagnostic('relay candidate: yes');
        }
      },
    );
    call.room = room;
    call.selectedPairReader = () async {
      final peer = call.peer;
      return peer is RtcLivePeer ? await peer.selectedPairType() : '';
    };
    _call = call;
    call.remoteStreams.listen((stream) {
      _remotePresent.value = true;
      _remoteVideo.value = true;
      noteCallDiagnostic('media: remote stream arrived');
      if (stream is rtc.MediaStream) {
        _remoteStream = stream;
        for (final t in stream.getTracks()) {
          noteCallDiagnostic('remote track ${t.kind} ${(t.muted ?? false) ? 'muted' : 'live'} enabled=${t.enabled}');
        }
        _attachRemote();
      }
    });
    if (incoming) {
      await call.answerWhenOffered();
    } else {
      await call.start(uid: peerUid, id: callId, video: video);
    }
  }

  bool _relaySeen = false;

  /// The site's ICE list, and what the log says when it cannot be had. A call still starts on the
  /// fallback list: a call that might connect is better than a call refused for a missing list,
  /// and the log line says which one it got.
  Future<List<Map<String, dynamic>>> _iceServers() async {
    final CallIceAnswer answer;
    try {
      answer = await fetchCallIceServers();
    } on CallSetupRefused {
      rethrow;
    } catch (e) {
      callDiagUpdate(iceNote: 'the site did not answer (${e.runtimeType})');
      throw const CallSetupRefused('the site did not answer for the ICE list');
    }
    final servers = answer.servers;
    final turn = servers.where(_isTurn).length;
    if (servers.isEmpty) {
      callDiagUpdate(iceNote: 'the site answered with no servers');
      throw const CallSetupRefused('the site answered with no ICE servers');
    }
    if (turn == 0) {
      /* a STUN only list is a call that connects on one network and carries nothing across a
         phone network - the exact failure the client reported. Refused, not hidden. */
      callDiagUpdate(iceNote: 'no TURN in the list (${servers.length} servers)');
      throw const CallSetupRefused('the site answered without a relay');
    }
    final ttl = answer.ttl;
    callDiagUpdate(
      iceServers: servers.length,
      turnServers: turn,
      iceNote: 'ok: ${servers.length} servers, turn $turn'
          '${ttl == null ? ', ttl not stated' : ', ttl ${ttl}s'}',
    );
    noteCallDiagnostic('ice: ${describeIceServers(servers)}'
        '${ttl == null ? ', ttl not stated' : ', ttl ${ttl}s'}');
    if (ttl != null && ttl < 3600) {
      /* a credential that dies inside the hour would need a refresh mid-call, which this call
         path does not do yet. It is written down so it is a known limit, not a surprise. */
      noteCallDiagnostic('ice: ttl under an hour - a long call would outlive it');
    }
    return servers;
  }

  /// Whether one entry of the site's list is a relay.
  static bool _isTurn(Map<String, dynamic> server) {
    final urls = server['urls'];
    final list = urls is List ? urls.whereType<String>() : <String>['$urls'];
    return list.any((u) {
      final lower = u.toLowerCase();
      return lower.startsWith('turn:') || lower.startsWith('turns:');
    });
  }

  /// Whether the call is running without a camera because the camera was refused or missing.
  /// A voice call is still a call: the screen says so instead of pretending the picture failed.
  bool audioOnly = false;

  /// Ask for the microphone and camera before the site is told the call was answered.
  ///
  /// Answering is a promise that this side can hear and speak. Sending the answer first and only
  /// then finding out the camera and microphone are refused leaves the caller connected to
  /// silence, which is exactly the call that was lost. This is idempotent: the media it acquired is
  /// the media the call then uses.
  Future<void> prepareMedia({required bool video}) async {
    await _getMedia(video);
  }

  Future<Object?> _getMedia(bool video) async {
    if (_media != null) return _media;
    if (video) {
      try {
        final stream = await rtc.navigator.mediaDevices.getUserMedia({
          'audio': true,
          'video': {
            'facingMode': 'user',
            'width': {'ideal': 720},
            'height': {'ideal': 1280},
            'frameRate': {'ideal': 20},
          },
        });
        _media = stream;
        for (final t in stream.getTracks()) {
          noteCallDiagnostic('local track ${t.kind} ${(t.muted ?? false) ? 'muted' : 'live'} enabled=${t.enabled}');
        }
        final renderer = _localRenderer ??= rtc.RTCVideoRenderer();
        await renderer.initialize();
        renderer.srcObject = stream;
        return stream;
      } catch (e) {
        /* the camera was refused or is not there: a voice call is still a call, so the audio is
           asked for on its own instead of failing the whole call */
        audioOnly = true;
        noteCallDiagnostic('media: no camera ($e) - asking for sound only');
      }
    }
    final stream = await rtc.navigator.mediaDevices.getUserMedia({'audio': true, 'video': false});
    _media = stream;
    for (final t in stream.getTracks()) {
      noteCallDiagnostic('local track ${t.kind} ${(t.muted ?? false) ? 'muted' : 'live'} enabled=${t.enabled}');
    }
    return stream;
  }


  @override
  Future<void> leave() async {
    _call?.hangup();
    await _stopMedia();
  }

  @override
  Future<void> dispose() async {
    await leave();
    await _call?.dispose();
    _call = null;
    await _localRenderer?.dispose();
    await _remoteRenderer?.dispose();
    _localRenderer = null;
    _remoteRenderer = null;
    _remotePresent.dispose();
  }

  Future<void> _stopMedia() async {
    final media = _media;
    _media = null;
    if (media == null) return;
    for (final track in media.getTracks()) {
      try {
        await track.stop();
      } catch (_) {}
    }
    try {
      await media.dispose();
    } catch (_) {}
  }

  @override
  Future<void> setLook(String look) async {}

  @override
  Future<void> setMuted(bool muted) async => _call?.setMuted(muted);

  @override
  Future<void> setSpeaker(bool on) async {
    try {
      await rtc.Helper.setSpeakerphoneOn(on);
    } catch (_) {/* a platform without a speaker route keeps its default */}
  }

  @override
  Future<void> setCameraEnabled(bool on) async => _call?.setCameraEnabled(on);

  @override
  Future<void> switchCamera() async {
    final media = _media;
    if (media == null) return;
    for (final track in media.getVideoTracks()) {
      try {
        await rtc.Helper.switchCamera(track);
      } catch (_) {}
    }
  }

  /// Puts the far side's stream on the renderer. Called both when the stream arrives and when the
  /// view is first built, so neither order loses it.
  void _attachRemote() {
    final renderer = _remoteRenderer;
    final stream = _remoteStream;
    if (renderer == null || stream == null) return;
    renderer.srcObject = stream;
    noteCallDiagnostic('media: remote stream attached');
  }

  @override
  Widget? remoteView({Key? key}) {
    final renderer = _remoteRenderer ??= rtc.RTCVideoRenderer();
    _prepare(renderer);
    _attachRemote();
    return rtc.RTCVideoView(
      renderer,
      key: key,
      objectFit: rtc.RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
    );
  }

  @override
  Widget? localView({Key? key}) {
    if (!_video) return null;
    final renderer = _localRenderer ??= rtc.RTCVideoRenderer();
    _prepare(renderer);
    return rtc.RTCVideoView(
      renderer,
      key: key,
      mirror: true,
      objectFit: rtc.RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
    );
  }

  void _prepare(rtc.RTCVideoRenderer renderer) {
    /* initialize is async and idempotent enough for a rebuild: a renderer that is already
       initialized ignores this, and one that fails simply shows nothing rather than throwing
       inside build */
    renderer.initialize().catchError((_) {});
  }

  @override
  ValueListenable<bool> get remotePresent => _remotePresent;

  @override
  ValueListenable<bool> get remoteVideoLive => _remoteVideo;

  @override
  String get diagnostics =>
      'room=${_call?.room ?? ''} peer=${_remotePresent.value} video=${_remoteVideo.value}';
}

/// The factory the app uses, once the switch is on.
Future<CallEngine> Function() socketCallEngineFactory = () async => SocketCallEngine();
