import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;

import 'live_api.dart';
import 'live_engine.dart';

/// The live room's media on the site's own SFU, behind the same [LiveEngine] the screens already
/// use.
///
/// The site's browser client is the reference and this file follows it step for step: one
/// publishing connection per publisher, one receiving connection per viewer, and the app secret
/// never leaves the server. Everything here is transport only - who may publish, who is host and
/// what the room shows are the room's business, not this engine's.
///
/// The seven calls are the site's own (`live/sfu-session`, `sfu-publish`, `sfu-keep`, `sfu-close`,
/// `sfu-room`, `sfu-subscribe`, `sfu-answer`), reached through [sfuCall] so a test can answer them
/// without a network.

/// One SFU call: the action name, the body the site expects, and its answer.
typedef SfuCall = Future<Map<String, dynamic>> Function(String action, Map<String, dynamic> body,
    {bool get});

/// The real one: the site's own live actions, with the app's session.
Future<Map<String, dynamic>> _siteSfuCall(String action, Map<String, dynamic> body,
    {bool get = false}) async {
  /* the action's own name goes into every failure: "the sfu would not answer" without knowing
     whether it was the room, the session, the subscribe or the answer is a report nobody can act
     on, and the watcher is the one that fails */
  final Map<String, dynamic> response;
  try {
    response = get
        ? await liveGet('live/sfu-$action', body.map((k, v) => MapEntry(k, '$v')))
        : await livePost('live/sfu-$action', body);
  } catch (e) {
    _recordSfuAnswer(action, {'ok': false, 'error': '$e'});
    throw StateError('sfu $action: $e');
  }
  /* the site's verdict, not just its payload: a refused session read as an empty one is what
     turned "the site said no" into "the sfu opened no session" on the screen */
  final answer = liveChecked(response);
  _recordSfuAnswer(action, answer);
  return answer;
}

/// Swapped in tests; the site's actions otherwise.
SfuCall sfuCall = _siteSfuCall;

/// The site's own error code from every `sfu-*` answer, newest last.
///
/// The room 617 failure came back as HTTP 200 with the reason inside the body
/// (`not_found_track_error`), and the app threw it away: a failure with no code is a report nobody
/// can act on. Every answer that is not ok is written here and drawn on the details panel.
final ValueNotifier<List<String>> sfuErrorLog = ValueNotifier<List<String>>(const []);

void _recordSfuAnswer(String action, Map<String, dynamic> body) {
  final code = '${body['errorCode'] ?? body['error_code'] ?? body['error'] ?? ''}'.trim();
  final ok = body['ok'];
  if (code.isEmpty && ok != false) return;
  final line = '$action ${code.isEmpty ? 'not ok' : code}';
  final next = [...sfuErrorLog.value, line];
  sfuErrorLog.value = next.length > 8 ? next.sublist(next.length - 8) : next;
  debugPrint('live: sfu $line');
}

/// The live room's engine. One line here is the whole transport decision, so a build that has to
/// go back to a peer-to-peer room can be pointed at another [LiveEngine] without touching a screen.
Future<LiveEngine> Function() liveEngineFactory = () async => SfuLiveEngine();

/// The site's own ICE list when it offers one, Cloudflare's STUN when it does not. TURN is the
/// server's business: the SFU hands out its own candidates.
List<Map<String, dynamic>> sfuIceServers = const [
  {'urls': 'stun:stun.cloudflare.com:3478'},
];

/// A live room on the SFU.
class SfuLiveEngine implements LiveEngine {
  SfuLiveEngine({this.pollInterval = const Duration(seconds: 5)});

  /// How often the room's published tracks are re-read while watching. The site asks on demand;
  /// the app has no roster hook in the engine, so it asks on a slow clock instead.
  final Duration pollInterval;

  String _postId = '';
  String _selfUid = '';
  bool _publishing = false;
  bool _disposed = false;

  rtc.MediaStream? _local;
  rtc.RTCVideoRenderer? _localRenderer;
  rtc.RTCPeerConnection? _pubPc;
  String _pubSession = '';
  Timer? _keep;

  rtc.RTCPeerConnection? _subPc;
  String _subSession = '';
  final Map<String, int> _midOwner = {}; // mid -> uid, from sfu-subscribe
  final Map<int, rtc.RTCVideoRenderer> _renderers = {};
  final Map<int, rtc.MediaStream> _streams = {};
  final Set<int> _wanted = {};
  Timer? _poll;

  /// True while the room has no publisher yet: a host that is still starting is not a broken room,
  /// so the screen says so instead of failing.
  final ValueNotifier<bool> waitingForHost = ValueNotifier<bool>(false);
  Timer? _hostRetry;
  DateTime? _openedAt;
  bool _negotiating = false;
  bool _loggedTrackShape = false;

  /// The first answer of each kind, kept where a screen can show them: on a phone there is no
  /// console to read, and the first session id and the real track keys are what explains a room
  /// that will not open.
  final ValueNotifier<List<String>> diagnostics = ValueNotifier<List<String>>([]);

  /// False the moment the broadcast is known to be gone, so no screen keeps counting a live that
  /// the server has already ended. A publish that dies is not a detail: the host was told he was
  /// on air for three minutes over a room the server had removed.
  final ValueNotifier<bool> publishAlive = ValueNotifier<bool>(true);

  void _markPublishLost(String why) {
    if (!publishAlive.value) return;
    _note('publish lost: $why');
    publishAlive.value = false;
  }

  void _note(String line) {
    final next = [...diagnostics.value, line];
    diagnostics.value = next.length > 12 ? next.sublist(next.length - 12) : next;
    debugPrint('live: $line');
  }

  final ValueNotifier<bool> _remote = ValueNotifier<bool>(false);
  final ValueNotifier<double?> _aspect = ValueNotifier<double?>(null);

  @override
  ValueListenable<bool> get remotePresent => _remote;

  @override
  ValueListenable<double?> get streamAspect => _aspect;

  @override
  bool get publishing => _publishing;

  /// True while a receiving connection is up and carries at least one picture.
  bool get watching => _subPc != null;

  @override
  Future<void> join({required LiveCredentials credentials, required bool host}) async {
    /* the SFU is keyed by the room, and the person is the site's own uid: an empty one gets a
       session nobody can match against the roster */
    if (credentials.postId.isEmpty) {
      throw StateError('live room without a post id');
    }
    _postId = credentials.postId;
    _selfUid = credentials.uid;
    if (host) await startPublishing();
    _startPolling();
  }

  @override
  Future<void> startPublishing() async {
    if (_disposed || _publishing) return;
    /* a phone's own default for getUserMedia is whatever the platform feels like - often 640x480 -
       and a live that looks soft is the first thing anybody notices. The ideal is 720p at 30, and
       the bitrate is capped below so a moving picture does not eat the uplink. */
    final media = await rtc.navigator.mediaDevices.getUserMedia({
      'audio': true,
      'video': {
        'facingMode': 'user',
        'width': {'ideal': 1280},
        'height': {'ideal': 720},
        'frameRate': {'ideal': 30, 'max': 30},
      },
    });
    _local = media;
    try {
      await _openPublisher(media);
    } catch (e) {
      /* a publish that did not open leaves no half session behind: the camera goes back and the
         caller sees the failure, which is what the screen's fallback is for */
      await _closePublisher(unpublish: true);
      for (final t in media.getTracks()) {
        try {
          await t.stop();
        } catch (_) {}
      }
      try {
        await media.dispose();
      } catch (_) {}
      _local = null;
      rethrow;
    }
    _publishing = true;
    publishAlive.value = true;
    debugPrint('live: sfu publishing room=$_postId uid=$_selfUid');
  }

  Future<void> _openPublisher(rtc.MediaStream media) async {
    /* Everything that can take time happens BEFORE the session is opened: the camera is already
       running by the time this is called, but the transceivers, the bitrate and the offer all take
       a moment, and Cloudflare closes a session that has no peer attached within 10 to 20 seconds.
       The site's own client keeps the gap at about three seconds, and a measured 20 second gap
       comes back 400 «الـSFU رفض النشر» with `410 session_error` from Cloudflare. */
    final pc = await rtc.createPeerConnection({
      'iceServers': sfuIceServers,
      'sdpSemantics': 'unified-plan',
    });
    _pubPc = pc;
    for (final track in media.getTracks()) {
      await pc.addTrack(track, media);
    }
    /* one and a half megabits is enough for 720p30 and leaves room for the audio on a phone
       uplink; a failure to apply it never stops the broadcast */
    try {
      for (final sender in await pc.getSenders()) {
        if (sender.track?.kind != 'video') continue;
        final params = sender.parameters;
        params.encodings ??= [rtc.RTCRtpEncoding()];
        for (final e in params.encodings!) {
          e.maxBitrate = 1500000;
          e.maxFramerate = 30;
        }
        await sender.setParameters(params);
      }
    } catch (_) {}
    final offer = await pc.createOffer();
    await pc.setLocalDescription(offer);
    await _waitForIce(pc);

    /* the site's own track names: camera for the picture, mic for the sound */
    final tracks = <Map<String, String>>[];
    for (final tr in await pc.getTransceivers()) {
      final mid = tr.mid;
      final kind = tr.sender.track?.kind ?? '';
      if (mid.isEmpty || kind.isEmpty) continue;
      tracks.add({'mid': mid, 'name': kind == 'video' ? 'camera' : 'mic'});
    }
    if (tracks.isEmpty) throw StateError('no track to publish');

    final local = await pc.getLocalDescription();
    /* the session is opened here, with the offer in hand, and the publish follows immediately */
    final session = await sfuCall('session', {'post_id': _postId});
    _pubSession = '${session['sessionId'] ?? ''}';
    if (_pubSession.isEmpty) throw StateError('the sfu opened no session');
    _note('publish session $_pubSession');
    final Map<String, dynamic> answer;
    try {
      answer = await sfuCall('publish', {
        'post_id': _postId,
        'session_id': _pubSession,
        'sdp': local?.sdp ?? '',
        'tracks': jsonEncode(tracks),
      });
    } catch (e) {
      /* a session Cloudflare has already dropped cannot be published into: say so at once and let
         the caller start again from a fresh session rather than leaving a dead broadcast on screen */
      _note('publish refused, starting over: $e');
      rethrow;
    }
    /* the site answers the publish with the session it actually keeps: that id is what the keep
       has to send, not the one the session call handed back before the publish */
    final publishedSession = '${answer['sessionId'] ?? answer['session_id'] ?? ''}'.trim();
    if (publishedSession.isNotEmpty && publishedSession != _pubSession) {
      _note('publish session is $publishedSession');
      _pubSession = publishedSession;
    }
    final sdp = _sdpOf(answer['sessionDescription']);
    if (sdp.isEmpty) throw StateError('the sfu answered nothing');
    await pc.setRemoteDescription(rtc.RTCSessionDescription(sdp, _typeOf(answer['sessionDescription'])));

    /* the session dies if it is not kept alive, and a dead session drops every viewer */
    /* the keep is tied to the publish, not to a clock that outlives it: the first beat starts when
       publishing starts, every beat re-checks, and the last one stops the timer */
    _keep?.cancel();
    /* the server gives a publish about twelve seconds before it marks it dead, so a thirty second
       beat was already too late: the room 617 publish died at 21:42:36 with the first keep still
       eighteen seconds away. Eight seconds is inside that window on every retry. */
    _keep = Timer.periodic(const Duration(seconds: 8), (t) {
      if (!_publishing || _disposed || _pubSession.isEmpty) {
        t.cancel();
        _keep = null;
        return;
      }
      /* ok can be false under a success envelope: that is a session that has died, and carrying on
         as if it were alive is exactly how a room looks connected while nothing is published */
      /* the session id goes with the beat: a host who also watches his own room has a second
         session open, and a keep with no session on it can land on the wrong one */
      sfuCall('keep', {'post_id': _postId, 'session_id': _pubSession}).then((r) {
        if (r['ok'] == false) {
          _note('keep refused: the session is gone');
          _markPublishLost('the site no longer has this publish');
          t.cancel();
          _keep = null;
        }
      }).catchError((Object e) {
        _note('keep failed: $e');
        debugPrint('live: sfu keep failed room=$_postId: $e');
      });
    });
  }

  @override
  Future<void> stopPublishing() async {
    if (!_publishing && _pubPc == null) return;
    _publishing = false;
    await _closePublisher(unpublish: true);
    final media = _local;
    _local = null;
    if (media != null) {
      for (final t in media.getTracks()) {
        try {
          await t.stop();
        } catch (_) {}
      }
      try {
        await media.dispose();
      } catch (_) {}
    }
    debugPrint('live: sfu stopped publishing room=$_postId uid=$_selfUid');
  }

  /// The call that actually ends a publish. It is awaited and its failure is logged, never
  /// skipped: on the site this was a call that did not exist behind an `if`, so a handed-over host
  /// kept publishing and nobody noticed.
  Future<void> _closePublisher({required bool unpublish}) async {
    _keep?.cancel();
    _keep = null;
    final session = _pubSession;
    _pubSession = '';
    final pc = _pubPc;
    _pubPc = null;
    if (pc != null) {
      try {
        await pc.close();
      } catch (_) {}
    }
    if (session.isEmpty) return;
    try {
      final ack = await sfuCall('close', {
        'post_id': _postId,
        'session_id': session,
        if (unpublish) 'unpublish': '1',
      });
      if (ack['ok'] == false) {
        debugPrint('live: sfu close answered not ok session=$session room=$_postId');
      }
    } catch (e) {
      debugPrint('live: sfu close failed session=$session room=$_postId: $e');
    }
  }

  void _startPolling() {
    _poll?.cancel();
    _poll = Timer.periodic(pollInterval, (t) => unawaited(_syncPublishers()));
    unawaited(_syncPublishers());
  }

  /// Subscribes to whoever is publishing and nobody else. The SFU's own list is the truth: a host
  /// who handed over disappears from it, which is how the old host's tile goes dark without the
  /// room having to tell the engine anything.
  Future<void> _syncPublishers() async {
    if (_disposed || _postId.isEmpty) return;
    if (_negotiating) return;
    _negotiating = true;
    try {
      final room = await sfuCall('room', {'post_id': _postId}, get: true);
      final pubs = (room['pubs'] as List? ?? const []).whereType<Map>();
      final wanted = <int>{};
      for (final p in pubs) {
        final uid = int.tryParse('${p['uid'] ?? ''}') ?? 0;
        final tracks = (p['tracks'] as List? ?? const []);
        /* our own publish is not something to receive: the room 617 log shows a second session
           opened two seconds after the publish, and the SFU then answered not_found_track_error on
           the track that had been working. The session id is the honest test - the uid the room
           reports is not always the one this engine was handed. */
        final sid = '${p['sessionId'] ?? ''}';
        if (sid.isNotEmpty && sid == _pubSession) continue;
        if (uid == 0 || '$uid' == _selfUid) continue;
        if (tracks.isEmpty) continue;
        wanted.add(uid);
      }
      if (wanted.isEmpty) {
        if (_wanted.isNotEmpty) {
          _wanted.clear();
          await _resetSubscriber();
          _remote.value = false;
        }
        return;
      }
      if (setEquals(wanted, _wanted) && _subPc != null) return;
      await _subscribe(wanted);
    } catch (e) {
      debugPrint('live: sfu room read failed room=$_postId: $e');
    } finally {
      _negotiating = false;
    }
  }

  Future<void> _subscribe(Set<int> uids) async {
    if (_openedAt == null) _openedAt = DateTime.now();
    /* one receiving connection carries every publisher: a second tracks/new that lands while the
       first exchange is open comes back 406, so the session is rebuilt instead of patched */
    await _resetSubscriber();
    /* the room is read first: the session must be followed by the subscribe with nothing slow in
       between, because a session with no peer attached is dropped by Cloudflare in 10 to 20 seconds */
    final room = await sfuCall('room', {'post_id': _postId}, get: true);
    final pubs = (room['pubs'] as List? ?? const []).whereType<Map>();
    final ask = <Map<String, String>>[];
    final owner = <String, int>{}; // "sessionId|trackName" -> uid
    for (final p in pubs) {
      final uid = int.tryParse('${p['uid'] ?? ''}') ?? 0;
      if (!uids.contains(uid)) continue;
      final sid = '${p['sessionId'] ?? ''}';
      for (final name in (p['tracks'] as List? ?? const [])) {
        ask.add({'sessionId': sid, 'trackName': '$name'});
        owner['$sid|$name'] = uid;
      }
    }
    if (ask.isEmpty) {
      _wanted.clear();
      /* the host may still be starting: the room is read again every two seconds for fifteen
         seconds before the wait counts as a room with nobody in it */
      final since = _openedAt ?? DateTime.now();
      _openedAt = since;
      final left = DateTime.now().difference(since).inSeconds;
      waitingForHost.value = left < 15;
      if (left < 15) {
        _hostRetry?.cancel();
        _hostRetry = Timer(const Duration(seconds: 2), () {
          if (_disposed) return;
          final again = <int>{...uids};
          if (again.isEmpty) return;
          _subscribe(again);
        });
      }
      return;
    }
    waitingForHost.value = false;
    _hostRetry?.cancel();

    final session = await sfuCall('session', {'post_id': _postId});
    final sessionId = '${session['sessionId'] ?? ''}';
    if (sessionId.isEmpty) return;
    _subSession = sessionId;

    final pc = await rtc.createPeerConnection({
      'iceServers': sfuIceServers,
      'sdpSemantics': 'unified-plan',
    });
    _subPc = pc;
    /* the site sends `pubs` as a JSON string, not an array: the route reads it with
       json_decode, and an array arrives as nothing to decode. Same for `tracks` on publish. */
    final answer = await sfuCall('subscribe', {
      'post_id': _postId,
      'session_id': sessionId,
      'pubs': jsonEncode(ask),
    });
    final sdp = _sdpOf(answer['sessionDescription']);
    if (sdp.isEmpty) throw StateError('the sfu sent no offer');

    /* the mids come back in the order the tracks were asked for, each named after its publisher */
    for (final row in (answer['tracks'] as List? ?? const []).whereType<Map>()) {
      /* the track rows are Cloudflare's own and are passed through unmapped, so the keys are read
         from what actually arrives rather than assumed; the first answer is logged once */
      if (!_loggedTrackShape) {
        _loggedTrackShape = true;
        _note('track row keys ${row.keys.toList()}');
      }
      final mid = '${row['mid'] ?? row['trackMid'] ?? ''}';
      final sid = '${row['sessionId'] ?? row['session_id'] ?? ''}';
      final name = '${row['trackName'] ?? row['track_name'] ?? row['name'] ?? ''}';
      final uid = owner['$sid|$name'] ?? 0;
      if (mid.isNotEmpty && uid != 0) _midOwner[mid] = uid;
    }

    pc.onTrack = (event) async {
      final uid = _midOwner['${event.transceiver?.mid ?? ''}'] ?? 0;
      if (uid == 0) return;
      final stream = event.streams.isNotEmpty ? event.streams.first : null;
      if (stream == null) return;
      _streams[uid] = stream;
      final renderer = _renderers.putIfAbsent(uid, () => rtc.RTCVideoRenderer());
      try {
        await renderer.initialize();
      } catch (_) {}
      renderer.srcObject = stream;
      _remote.value = true;
      _notifyAspect(uid, stream);
      debugPrint('live: sfu track from uid=$uid room=$_postId');
    };

    await pc.setRemoteDescription(rtc.RTCSessionDescription(sdp, 'offer'));
    final local = await pc.createAnswer();
    await pc.setLocalDescription(local);
    await _waitForIce(pc);
    final mine = await pc.getLocalDescription();
    final ack = await sfuCall('answer', {
      'post_id': _postId,
      'session_id': sessionId,
      'sdp': mine?.sdp ?? '',
    });
    if (ack['ok'] == false) debugPrint('live: sfu refused the answer room=$_postId');
    _wanted
      ..clear()
      ..addAll(uids);
  }

  void _notifyAspect(int uid, rtc.MediaStream stream) {
    final track = stream.getVideoTracks().isNotEmpty ? stream.getVideoTracks().first : null;
    if (track == null) return;
    final w = track.getSettings()['width'];
    final h = track.getSettings()['height'];
    final width = w is num ? w.toDouble() : 0;
    final height = h is num ? h.toDouble() : 0;
    if (width > 0 && height > 0) _aspect.value = width / height;
  }

  Future<void> _resetSubscriber() async {
    final pc = _subPc;
    _subPc = null;
    final session = _subSession;
    _subSession = '';
    _midOwner.clear();
    if (pc != null) {
      try {
        await pc.close();
      } catch (_) {}
    }
    if (session.isNotEmpty) {
      try {
        await sfuCall('close', {'post_id': _postId, 'session_id': session});
      } catch (e) {
        debugPrint('live: sfu close subscriber failed: $e');
      }
    }
  }

  Future<void> _waitForIce(rtc.RTCPeerConnection pc) async {
    /* the site waits 3 seconds and sends what it has: an SFU takes the candidates it needs from
       the SDP, and waiting for "complete" can hang on a phone */
    final done = Completer<void>();
    final timer = Timer(const Duration(seconds: 3), () {
      if (!done.isCompleted) done.complete();
    });
    pc.onIceGatheringState = (rtc.RTCIceGatheringState state) {
      if (state == rtc.RTCIceGatheringState.RTCIceGatheringStateComplete && !done.isCompleted) {
        done.complete();
      }
    };
    await done.future;
    timer.cancel();
  }

  @override
  Future<void> leave() async {
    _poll?.cancel();
    _poll = null;
    await stopPublishing();
    await _resetSubscriber();
    for (final r in _renderers.values) {
      try {
        await r.dispose();
      } catch (_) {}
    }
    _renderers.clear();
    final localRenderer = _localRenderer;
    _localRenderer = null;
    if (localRenderer != null) {
      try {
        await localRenderer.dispose();
      } catch (_) {}
    }
    _streams.clear();
    _wanted.clear();
    _remote.value = false;
    _aspect.value = null;
  }

  @override
  Future<void> setLook(String look) async {}

  @override
  Future<void> setMuted(bool muted) async {
    for (final t in _local?.getAudioTracks() ?? const <rtc.MediaStreamTrack>[]) {
      t.enabled = !muted;
    }
  }

  @override
  Future<void> setCameraEnabled(bool on) async {
    for (final t in _local?.getVideoTracks() ?? const <rtc.MediaStreamTrack>[]) {
      t.enabled = on;
    }
  }

  @override
  bool get micOn {
    final tracks = _local?.getAudioTracks() ?? const <rtc.MediaStreamTrack>[];
    return tracks.isEmpty ? false : tracks.any((t) => t.enabled);
  }

  @override
  bool get cameraOn {
    final tracks = _local?.getVideoTracks() ?? const <rtc.MediaStreamTrack>[];
    return tracks.isEmpty ? false : tracks.any((t) => t.enabled);
  }

  @override
  Future<void> switchCamera() async {
    /* the phone flips its own camera: with the camera plugin that is a track switch, and the
       sender keeps sending the new track */
    final pc = _pubPc;
    final media = _local;
    if (pc == null || media == null) return;
    final tracks = media.getVideoTracks();
    if (tracks.isEmpty) return;
    await rtc.Helper.switchCamera(tracks.first);
  }

  /// This phone's own picture, while it publishes.
  @override
  Widget? localView({Key? key}) {
    final media = _local;
    if (!_publishing || media == null) return null;
    final renderer = _localRenderer ??= rtc.RTCVideoRenderer();
    if (renderer.srcObject != media) {
      unawaited(renderer.initialize().then((_) {
        renderer.srcObject = media;
      }).catchError((Object _) {}));
    }
    /* Mirrored, and only here. The host is looking at himself, and every app he knows shows that
       picture as a mirror; unmirrored it reads to him as "the camera is flipped". This renderer is
       the host's own (`_localRenderer`), separate from every viewer's (`_renderers[uid]`), and the
       published frame is never mirrored, so nothing a viewer receives changes. */
    return rtc.RTCVideoView(renderer,
        key: key, mirror: true, objectFit: rtc.RTCVideoViewObjectFit.RTCVideoViewObjectFitCover);
  }

  /// The first remote picture: the room's main tile keeps working exactly as it did.
  @override
  Widget? remoteView({Key? key}) {
    final uid = _streams.keys.isEmpty ? 0 : _streams.keys.first;
    return uid == 0 ? null : remoteViewFor('$uid', key: key);
  }

  /// One publisher's picture, by the site's uid. The room's guest tile asks for its own.
  Widget? remoteViewFor(String uid, {Key? key}) {
    final id = int.tryParse(uid) ?? 0;
    final renderer = _renderers[id];
    if (id == 0 || renderer == null) return null;
    /* cover, not contain: the room's picture fills the phone the way the reference app does it.
       contain drew a narrow column with black at both sides, which is what the client saw. The
       mirror stays off: a viewer must see the room as it is, and the published frame is never
       mirrored in the first place. */
    return rtc.RTCVideoView(renderer, key: key, mirror: false, objectFit: rtc.RTCVideoViewObjectFit.RTCVideoViewObjectFitCover);
  }

  /// True while this uid has a picture.
  bool hasRemote(String uid) => _streams.containsKey(int.tryParse(uid) ?? 0);

  @override
  Future<String> captureCover({int uid = 0}) async => '';

  /// The site answers `{type, sdp}`; a plain string is accepted too, because that is what the
  /// page's own client sends and what an older server might still return.
  static String _sdpOf(Object? description) {
    if (description is Map) return '${description['sdp'] ?? ''}';
    return description is String ? description : '';
  }

  static String _typeOf(Object? description) {
    if (description is Map) {
      final type = '${description['type'] ?? ''}';
      if (type.isNotEmpty) return type;
    }
    return 'answer';
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    _hostRetry?.cancel();
    await leave();
    diagnostics.dispose();
    _remote.dispose();
    _aspect.dispose();
  }
}
