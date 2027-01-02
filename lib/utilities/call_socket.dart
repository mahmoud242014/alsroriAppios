import 'dart:async';

import 'live_mesh.dart' show LivePeer, LivePeerFactory;
import 'call_diag.dart';
import 'call_diagnostics.dart';
import 'live_socket.dart';

/// A one-to-one call over the realtime socket: the signalling half only.
///
/// The site's own call client (alsrori-rtc.js) is the contract:
///   `call {to: <uid>, action: 'offer'|'answer'|'ice'|'hangup', sdp|ice, callId}`
/// delivered by the server to every socket of the target uid, with `call_undelivered`
/// when the target has none. The media goes straight between the two devices; the server
/// never sees it.
///
/// The peer connection is injected, so this file can be proven without a camera or a
/// device, and the engine that draws the picture lives in call_socket_engine.dart.

enum SocketCallState { idle, calling, connecting, connected, ended }

class SocketCall {
  SocketCall({
    required this.socket,
    required this.peerFactory,
    this.iceServers = const [],
    this.videoBitrate = 900000,
    this.getMedia,
    this.onLocalCandidate,
    this.peerStates,
    this.onPeerReady,
    this.restartOffer,
    this.log,
    this.graceWindow = const Duration(seconds: 8),
    this.maxRestarts = 2,
  });

  final LiveSocket socket;
  final LivePeerFactory peerFactory;
  final List<Map<String, dynamic>> iceServers;
  final int videoBitrate;

  /// Gets the local camera and microphone. Injected so a test never asks for hardware.
  final Future<Object?> Function(bool video)? getMedia;

  /// The peer connection's own state changes, as plain words ('connected', 'disconnected',
  /// 'failed'). Injected so the grace window and the restart can be proven without a network.
  final Stream<String>? peerStates;

  /// Called with the peer once it exists, so a caller can attach its own listeners.
  final void Function(LivePeer peer)? onPeerReady;

  /// A fresh offer with new ICE credentials, from whoever owns the peer connection. Null when the
  /// peer cannot restart ICE, in which case the call ends rather than pretending to recover.
  final Future<String> Function()? restartOffer;

  /// Where the call writes what happened to it. The engine points this at the in-app log.
  final void Function(String line)? log;

  /// How long a call waits for a dropped connection to come back before restarting ICE. The
  /// site's own client waits the same eight seconds, so both ends give up together.
  final Duration graceWindow;

  /// How many restarts before the call is over.
  final int maxRestarts;

  /// Every local ICE candidate, before it goes to the peer. The engine watches this for a relay
  /// candidate, which is the only proof that a TURN credential is in the path.
  final void Function(Map<String, dynamic> candidate)? onLocalCandidate;

  LivePeer? _peer;
  Object? _localStream;
  String peerUid = '';
  /* the site addresses a message to the peer's socket id, not to their uid: `peer_joined` is the
     only place that id is handed out, and a message addressed to a uid is one the server has
     nowhere to deliver */
  String peerSid = '';
  final Map<String, String> _sids = {};
  /* the room this call lives in, so leaving it can say so: the site's own client sends
     `leave_room` after the hangups, and a socket that never leaves keeps the room counted */
  String room = '';
  String callId = '';
  bool video = true;

  final _states = StreamController<SocketCallState>.broadcast();
  final _cancels = <void Function()>[];
  SocketCallState _state = SocketCallState.idle;
  final _remoteStream = StreamController<Object>.broadcast();
  bool _closed = false;

  SocketCallState get state => _state;
  Stream<SocketCallState> get states => _states.stream;
  Stream<Object> get remoteStreams => _remoteStream.stream;
  Object? get localStream => _localStream;
  LivePeer? get peer => _peer;

  /// Listen for this call's own messages. Safe to call once per call.
  void listen() {
    _cancels.add(socket.on('call', _onCall));
    _cancels.add(socket.on('peer_joined', (m) {
      final uid = '${m['uid'] ?? ''}';
      final sid = '${m['sid'] ?? ''}';
      if (uid.isEmpty || sid.isEmpty) return;
      _sids[uid] = sid;
      if (uid == peerUid) {
        peerSid = sid;
        _log('signalling: the other side is in the room');
        _resendOfferIfUnanswered();
      }
    }));
    _cancels.add(socket.on('call_undelivered', (m) {
      /* the other side has no socket at all: nobody is going to answer, so this ends
         rather than ringing into nothing */
      _setState(SocketCallState.ended);
    }));
  }

  /// Call [uid]. The offer goes out as soon as the camera is up.
  Future<void> start({required String uid, required String id, required bool video}) async {
    peerUid = uid;
    callId = id;
    this.video = video;
    if (peerUid.isEmpty) throw StateError('a call needs somebody to call');
    await _ensureSocket();
    listen();
    _setState(SocketCallState.calling);
    await _buildPeer();
    final peer = _peer!;
    await _sendOffer(peer);
    _watchSelectedPair();
  }

  /// Wait for the other side's offer and answer it as soon as it lands.
  ///
  /// This is the incoming half: the caller sends its offer when it learns the call was
  /// answered, so a callee that opens the socket first simply waits for it.
  Future<void> answerWhenOffered({Duration within = const Duration(seconds: 25)}) async {
    listen();
    final deadline = DateTime.now().add(within);
    while (_pendingOffer == null && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 40));
    }
    if (_pendingOffer == null) {
      _setState(SocketCallState.ended);
      return;
    }
    await answer();
  }

  /// Answer an offer that [handle] already saw. Kept separate so a screen can ring first
  /// and only then open the camera.
  Future<void> answer() async {
    if (_pendingOffer == null) return;
    await _ensureSocket();
    listen();
    final offer = _pendingOffer!;
    _pendingOffer = null;
    await _buildPeer();
    final peer = _peer!;
    try {
      await peer.setRemote(offer, type: 'offer');
      await _flushIce(peer);
      await peer.addLocalTracks(_localStream ?? Object());
      await peer.capVideoBitrate(videoBitrate);
      final answer = await peer.createAnswer();
      await peer.setLocal(answer, type: 'answer');
      _send('answer', {'sdp': answer});
      callDiagUpdate(answerReceived: callDiagnosticClock());
      _watchSelectedPair();
      _setState(SocketCallState.connecting);
    } catch (_) {
      _setState(SocketCallState.ended);
    }
  }

  /// Decline an incoming call before answering it: tell the caller, then stop.
  void decline() {
    _send('hangup', {});
    _finish();
  }

  /// Hang up an active call.
  void hangup() {
    _send('hangup', {});
    _finish();
  }

  Future<void> setMuted(bool muted) async {
    await _setTrackEnabled('audio', !muted);
  }

  Future<void> setCameraEnabled(bool on) async {
    await _setTrackEnabled('video', on);
  }

  /// Route audio to the speaker or the earpiece. The engine owns the platform call; here
  /// it is a no-op that keeps the surface honest for tests.
  Future<void> setSpeaker(bool on) async {}

  /// Switch between the front and back camera. The engine overrides it.
  Future<void> switchCamera() async {}

  Future<void> dispose() async {
    _finish();
    await _states.close();
    if (!_remoteStream.isClosed) await _remoteStream.close();
  }

  // ---- internals -------------------------------------------------------

  String? _pendingOffer;
  final _pendingIce = <Map<String, dynamic>>[];

  Future<void> _ensureSocket() async {
    if (!socket.isOpen) await socket.connect();
  }

  Timer? _grace;
  StreamSubscription<String>? _peerStateSub;
  int _restarts = 0;

  void _log(String line) => log?.call(line);

  /// One received signal, on the panel and on the site: the offer that arrived, the answer that
  /// came back, every candidate. The site keeps them next to the call row, so a call that never
  /// connects can be read from the server without the phone in hand.
  void _heard(String action) {
    callDiag(CallDiagEvent.received,
        callId: callId,
        room: room,
        uid: peerUid,
        code: 'call_$action:recv',
        channel: room,
        reason: 'call $action received from $peerUid');
  }

  /// Reads the candidate pair the connection picked, for the diagnostics panel. Set by the engine
  /// that owns a peer which can answer it; a peer that cannot leaves it null.
  Future<String> Function()? selectedPairReader;
  Timer? _pairTimer;

  void _watchSelectedPair() {
    _pairTimer?.cancel();
    final reader = selectedPairReader;
    if (reader == null) return;
    _pairTimer = Timer.periodic(const Duration(seconds: 3), (t) async {
      if (_closed || _peer == null) return t.cancel();
      try {
        final pair = await reader();
        if (pair.isNotEmpty && pair != callDiagnostic.value.selectedPair) {
          callDiagUpdate(selectedPair: pair);
          _log('ice: selected pair $pair');
        }
      } catch (_) {/* a peer that cannot say is not an error */}
    });
  }

  Future<void> _buildPeer() async {
    if (_peer != null) return;
    final peer = peerFactory(iceServers);
    _peer = peer;
    onPeerReady?.call(peer);
    final states = peerStates;
    if (states != null) {
      _peerStateSub = states.listen(_onPeerState);
    }
    peer.onRemoteStream((stream) {
      if (!_remoteStream.isClosed) _remoteStream.add(stream);
      _setState(SocketCallState.connected);
    });
    peer.onIce((candidate) {
      onLocalCandidate?.call(candidate);
      callDiagLocalCandidate();
      _send('ice', {'ice': candidate});
    });
    final media = getMedia == null ? null : await getMedia!(video);
    if (media != null) {
      _localStream = media;
      await peer.addLocalTracks(media);
    }
  }

  /// A call that loses its network gets [graceWindow] to come back before the ICE credentials are
  /// renewed, and two renewals before it is over. This is the site's own behaviour, and the reason
  /// it exists: a phone that switches between Wi-Fi and mobile data would otherwise end the call.
  void _onPeerState(String state) {
    callDiagUpdate(iceState: state);
    if (_closed) return;
    switch (state) {
      case 'connected':
      case 'completed':
        _grace?.cancel();
        _grace = null;
        _log('ice: connected');
        break;
      case 'failed':
        _log('ice: failed');
        _restart();
        break;
      case 'disconnected':
        _log('ice: disconnected');
        _grace?.cancel();
        _grace = Timer(graceWindow, _restart);
        break;
    }
  }

  void _restart() {
    _grace?.cancel();
    _grace = null;
    if (_closed) return;
    if (_restarts >= maxRestarts) {
      _log('ice: gave up');
      _finish();
      return;
    }
    _restarts++;
    _log('ice: restart $_restarts');
    final makeOffer = restartOffer;
    if (makeOffer == null) {
      _log('ice: this peer cannot restart');
      _finish();
      return;
    }
    makeOffer().then((sdp) async {
      if (_closed) return;
      if (sdp.isEmpty) {
        _log('ice: the restart produced no offer');
        _finish();
        return;
      }
      try {
        await _peer?.setLocal(sdp, type: 'offer');
        _lastOfferSdp = sdp;
        _send('offer', {'sdp': sdp});
        callDiagOffered();
        /* the same window again, and then the count above decides */
        _grace = Timer(graceWindow, _restart);
      } catch (_) {
        _log('ice: the restart could not be sent');
        _finish();
      }
    }).catchError((Object _) {
      _log('ice: the restart failed');
      _finish();
    });
  }

  Future<void> _sendOffer(LivePeer peer) async {
    try {
      await peer.capVideoBitrate(videoBitrate);
      final offer = await peer.createOffer();
      await peer.setLocal(offer, type: 'offer');
      _lastOfferSdp = offer;
      _send('offer', {'sdp': offer});
      callDiagOffered();
      _setState(SocketCallState.connecting);
    } catch (_) {
      _setState(SocketCallState.ended);
    }
  }

  void _onCall(Map<String, dynamic> m) {
    final from = '${m['from'] ?? ''}';
    if (from.isEmpty || from == socket.uid) return;
    final fromSid = '${m['from_sid'] ?? m['sid'] ?? ''}';
    if (fromSid.isNotEmpty) _sids[from] = fromSid;
    final action = '${m['action'] ?? ''}';
    final incomingCallId = '${m['callId'] ?? ''}';
    switch (action) {
      case 'offer':
        _heard('offer');
        /* an offer for a call this side has not started: the screen rings first and calls
           answer() when the person taps */
        peerUid = from;
        callId = incomingCallId;
        _pendingOffer = '${m['sdp'] ?? ''}';
        _setState(SocketCallState.calling);
        break;
      case 'answer':
        _heard('answer');
        if (_peer == null) return;
        final sdp = '${m['sdp'] ?? ''}';
        if (sdp.isEmpty) return;
        _answered = true;
        callDiagAnswered();
        _peer!.setRemote(sdp, type: 'answer').then((_) => _flushIce(_peer!)).catchError((_) {
          _setState(SocketCallState.ended);
        });
        break;
      case 'ice':
        _heard('ice');
        final ice = m['ice'];
        if (ice is! Map) return;
        callDiagRemoteCandidate();
        final candidate = Map<String, dynamic>.from(ice);
        final peer = _peer;
        if (peer == null || !peer.hasRemote) {
          _pendingIce.add(candidate);
          return;
        }
        peer.addIce(candidate).catchError((_) {});
        break;
      case 'hangup':
        _heard('hangup');
        _finish(notify: false);
        break;
    }
  }

  Future<void> _flushIce(LivePeer peer) async {
    final pending = List<Map<String, dynamic>>.from(_pendingIce);
    _pendingIce.clear();
    for (final candidate in pending) {
      try {
        await peer.addIce(candidate);
      } catch (_) {}
    }
  }

  Future<void> _setTrackEnabled(String kind, bool enabled) async {
    final stream = _localStream;
    if (stream == null) return;
    try {
      // ignore: avoid_dynamic_calls
      final tracks = (stream as dynamic).getTracks() as List;
      for (final track in tracks) {
        // ignore: avoid_dynamic_calls
        if (track.kind == kind) track.enabled = enabled;
      }
    } catch (_) {/* a fake stream without tracks is fine */}
  }

  /* The offer this side last put on the wire, and whether an answer has come back. The site routes a
     `call` by `to_sid`, and the callee's app may not have opened its socket when the caller sends:
     the message then has no destination and the caller sits on "connecting" for ever while its own
     ICE gathers relay candidates - exactly what the client saw on both phones. So the offer is
     re-sent the moment `peer_joined` names that socket, and only while it is still unanswered. */
  String _lastOfferSdp = '';
  bool _answered = false;

  void _resendOfferIfUnanswered() {
    if (_lastOfferSdp.isEmpty || _answered) return;
    _log('signalling: the offer goes out again to the socket that just joined');
    _send('offer', {'sdp': _lastOfferSdp});
  }

  void _send(String action, Map<String, dynamic> payload) {
    if (!socket.isOpen || peerUid.isEmpty) return;
    /* `to` is the uid, and it is the field that has to be there. The server's own code reads
       `to_sid` first and answers `call_undelivered` when it matches no socket, without falling
       through to `to`: a stale sid therefore drops a call whose uid was right all along. So only
       the uid goes out. */
    socket.send('call', {
      'to': int.tryParse(peerUid) ?? peerUid,
      'action': action,
      'callId': callId,
      ...payload,
    });
    /* one line per signal, on the panel and on the site: without these a call that rings and
       carries nothing says nothing about where it stopped */
    final what = action == 'offer'
        ? CallDiagEvent.token
        : action == 'answer'
            ? CallDiagEvent.answered
            : action == 'ice'
                ? CallDiagEvent.conn
                : CallDiagEvent.leave;
    callDiag(what,
        callId: callId,
        room: room,
        uid: peerUid,
        code: 'call_$action:sent',
        channel: room,
        reason: 'call $action sent to $peerUid');
  }

  void _finish({bool notify = true}) {
    _pairTimer?.cancel();
    _pairTimer = null;
    if (_closed) return;
    _closed = true;
    if (room.isNotEmpty && socket.isOpen) socket.send('leave_room', {'room': room});
    if (notify) _setState(SocketCallState.ended);
    _grace?.cancel();
    _grace = null;
    _peerStateSub?.cancel();
    _peerStateSub = null;
    for (final cancel in _cancels) {
      cancel();
    }
    _cancels.clear();
    final peer = _peer;
    _peer = null;
    peer?.close();
    _setState(SocketCallState.ended);
  }

  void _setState(SocketCallState next) {
    if (_state == next) return;
    _state = next;
    if (!_states.isClosed) _states.add(next);
  }
}
