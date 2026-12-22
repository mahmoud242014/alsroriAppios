import 'dart:async';

import 'live_mesh.dart' show LivePeer, LivePeerFactory;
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
  });

  final LiveSocket socket;
  final LivePeerFactory peerFactory;
  final List<Map<String, dynamic>> iceServers;
  final int videoBitrate;

  /// Gets the local camera and microphone. Injected so a test never asks for hardware.
  final Future<Object?> Function(bool video)? getMedia;

  /// Every local ICE candidate, before it goes to the peer. The engine watches this for a relay
  /// candidate, which is the only proof that a TURN credential is in the path.
  final void Function(Map<String, dynamic> candidate)? onLocalCandidate;

  LivePeer? _peer;
  Object? _localStream;
  String peerUid = '';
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

  Future<void> _buildPeer() async {
    if (_peer != null) return;
    final peer = peerFactory(iceServers);
    _peer = peer;
    peer.onRemoteStream((stream) {
      if (!_remoteStream.isClosed) _remoteStream.add(stream);
      _setState(SocketCallState.connected);
    });
    peer.onIce((candidate) {
      onLocalCandidate?.call(candidate);
      _send('ice', {'ice': candidate});
    });
    final media = getMedia == null ? null : await getMedia!(video);
    if (media != null) {
      _localStream = media;
      await peer.addLocalTracks(media);
    }
  }

  Future<void> _sendOffer(LivePeer peer) async {
    try {
      await peer.capVideoBitrate(videoBitrate);
      final offer = await peer.createOffer();
      await peer.setLocal(offer, type: 'offer');
      _send('offer', {'sdp': offer});
      _setState(SocketCallState.connecting);
    } catch (_) {
      _setState(SocketCallState.ended);
    }
  }

  void _onCall(Map<String, dynamic> m) {
    final from = '${m['from'] ?? ''}';
    if (from.isEmpty || from == socket.uid) return;
    final action = '${m['action'] ?? ''}';
    final incomingCallId = '${m['callId'] ?? ''}';
    switch (action) {
      case 'offer':
        /* an offer for a call this side has not started: the screen rings first and calls
           answer() when the person taps */
        peerUid = from;
        callId = incomingCallId;
        _pendingOffer = '${m['sdp'] ?? ''}';
        _setState(SocketCallState.calling);
        break;
      case 'answer':
        if (_peer == null) return;
        final sdp = '${m['sdp'] ?? ''}';
        if (sdp.isEmpty) return;
        _peer!.setRemote(sdp, type: 'answer').then((_) => _flushIce(_peer!)).catchError((_) {
          _setState(SocketCallState.ended);
        });
        break;
      case 'ice':
        final ice = m['ice'];
        if (ice is! Map) return;
        final candidate = Map<String, dynamic>.from(ice);
        final peer = _peer;
        if (peer == null || !peer.hasRemote) {
          _pendingIce.add(candidate);
          return;
        }
        peer.addIce(candidate).catchError((_) {});
        break;
      case 'hangup':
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

  void _send(String action, Map<String, dynamic> payload) {
    if (!socket.isOpen || peerUid.isEmpty) return;
    socket.send('call', {
      'to': int.tryParse(peerUid) ?? peerUid,
      'action': action,
      'callId': callId,
      ...payload,
    });
  }

  void _finish({bool notify = true}) {
    if (_closed) return;
    _closed = true;
    if (notify) _setState(SocketCallState.ended);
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
