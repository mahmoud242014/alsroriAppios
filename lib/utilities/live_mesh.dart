import 'dart:async';

import 'live_socket.dart';

/// The media mesh on top of [LiveSocket]: one peer connection per remote publisher.
///
/// This is the signalling and the bookkeeping only - who we are connected to, who asked
/// for a stream, which offer is outstanding, which ICE arrived before its description.
/// The peer connections themselves sit behind [LivePeer], so this file has no opinion
/// about WebRTC implementations and can be tested without one.
///
/// The rules below are the site's own, read from alsrori-live-rtc.js and the server:
/// - a viewer asks a publisher for a stream with `webrtc:subscribe`, and repeats it
///   every five seconds up to six times, because a subscribe that lands before the
///   publisher is publishing is dropped;
/// - a publisher answers a subscribe with an offer, unless it already has one on the
///   wire for that peer;
/// - two peers that both publish talk over one connection: when an offer arrives while
///   we hold a local offer, the site rolls its own offer back. Rolling back is not
///   exposed the same way in every WebRTC binding, so this closes that peer and answers
///   the incoming offer on a fresh connection instead - the site's own other pattern;
/// - publishing replaces peers: a second publish closes every peer and offers again,
///   because renegotiating a live connection with a new track did not deliver picture;
/// - every video sender is capped at 900 kbps;
/// - `webrtc:close` from the server means drop that peer now.

/// One peer connection, as this layer needs it.
abstract class LivePeer {
  /// Offer for our own stream to [uid]'s connection.
  Future<String> createOffer();

  /// Set our own description. [type] is 'offer' or 'answer'.
  Future<void> setLocal(String sdp, {required String type});

  /// Set the remote description. [type] is 'offer' or 'answer'.
  Future<void> setRemote(String sdp, {required String type});

  Future<String> createAnswer();

  /// The SDP of our current local description, after createOffer/setLocal.
  String? get localSdp;

  /// True once a remote description has been set, which is when ICE can be added.
  bool get hasRemote;

  Future<void> addIce(Map<String, dynamic> candidate);

  /// Add the local tracks being published to this connection.
  Future<void> addLocalTracks(Object stream);

  Future<void> close();

  /// Called with the remote stream once it arrives.
  void onRemoteStream(void Function(Object stream) handler);

  /// Called for each local ICE candidate, which goes to the peer over the socket.
  void onIce(void Function(Map<String, dynamic> candidate) handler);

  /// Cap every video sender, as the site does before and after negotiation.
  Future<void> capVideoBitrate(int bitsPerSecond);

}

/// Builds peers. A test supplies fakes; the app supplies flutter_webrtc.
typedef LivePeerFactory = LivePeer Function(List<Map<String, dynamic>> iceServers);

/// What a mesh needs from its room.
class LiveMeshConfig {
  final String roomId;
  final String selfUid;

  /// STUN servers handed to every peer. Empty means host candidates only.
  final List<Map<String, dynamic>> iceServers;

  /// How long to wait between subscribe retries, and how many.
  final Duration retryEvery;
  final int retryCount;

  /// The site's own cap for a phone's uplink.
  final int videoBitrate;

  const LiveMeshConfig({
    required this.roomId,
    required this.selfUid,
    this.iceServers = const [],
    this.retryEvery = const Duration(seconds: 5),
    this.retryCount = 6,
    this.videoBitrate = 900000,
  });

  LiveMeshConfig copyWith({String? roomId, String? selfUid}) => LiveMeshConfig(
        roomId: roomId ?? this.roomId,
        selfUid: selfUid ?? this.selfUid,
        iceServers: iceServers,
        retryEvery: retryEvery,
        retryCount: retryCount,
        videoBitrate: videoBitrate,
      );
}

class LiveMesh {
  LiveMesh({
    required this.socket,
    required LivePeerFactory peerFactory,
    required LiveMeshConfig config,
  })  : _factory = peerFactory,
        _config = config {
    _wire();
  }

  final LiveSocket socket;
  final LivePeerFactory _factory;
  LiveMeshConfig _config;

  final _peers = <String, _PeerEntry>{};
  final _cancels = <void Function()>[];
  final _streams = StreamController<({String uid, Object stream})>.broadcast();

  Object? _localStream;
  bool _publishing = false;
  bool _closed = false;

  LiveMeshConfig get config => _config;

  /// Remote streams as they arrive.
  Stream<({String uid, Object stream})> get streams => _streams.stream;

  /// Who we hold a connection to, for a screen that wants to show the state.
  List<String> get peers => _peers.keys.toList();

  bool get isPublishing => _publishing;

  void updateConfig(LiveMeshConfig next) => _config = next;

  void _wire() {
    void on(String type, void Function(Map<String, dynamic> m) fn) {
      _cancels.add(socket.on(type, fn));
    }

    /* somebody wants our picture */
    on('webrtc:subscribe', (m) {
      final from = _s(m['from']);
      if (from.isEmpty || from == _config.selfUid) return;
      if (!_publishing || _localStream == null) return;
      final entry = _entry(from);
      if (entry.localOfferOutstanding) return;
      _offerTo(from, entry);
    });

    on('webrtc:offer', (m) async {
      final from = _s(m['from']);
      final sdp = m['sdp'];
      if (from.isEmpty || from == _config.selfUid) return;
      final remoteSdp = _sdpOf(sdp);
      if (remoteSdp.isEmpty) return;
      await _answer(from, remoteSdp);
    });

    on('webrtc:answer', (m) async {
      final from = _s(m['from']);
      final remoteSdp = _sdpOf(m['sdp']);
      final entry = _peers[from];
      if (entry == null || remoteSdp.isEmpty) return;
      try {
        await entry.peer.setRemote(remoteSdp, type: 'answer');
        entry.localOfferOutstanding = false;
        await _flushIce(entry);
      } catch (_) {
        _dropPeer(from);
      }
    });

    on('webrtc:ice', (m) async {
      final from = _s(m['from']);
      final candidate = m['candidate'];
      if (from.isEmpty || candidate is! Map) return;
      final entry = _entry(from);
      final ice = Map<String, dynamic>.from(candidate);
      if (!entry.peer.hasRemote) {
        entry.pendingIce.add(ice);
        return;
      }
      try {
        await entry.peer.addIce(ice);
      } catch (_) {/* a candidate that arrives too late is not fatal */}
    });

    on('webrtc:close', (m) {
      final uid = _s(m['uid']);
      if (uid.isNotEmpty) _dropPeer(uid);
    });
  }

  /// Ask [uid] for its picture, and keep asking until it arrives.
  void watch(String uid) {
    if (uid.isEmpty || uid == _config.selfUid) return;
    final entry = _entry(uid);
    entry.watching = true;
    _subscribe(uid);
    entry.retry?.cancel();
    entry.tries = 0;
    entry.retry = Timer.periodic(_config.retryEvery, (t) {
      if (entry.streamArrived || _closed) {
        t.cancel();
        return;
      }
      entry.tries += 1;
      if (entry.tries > _config.retryCount) {
        t.cancel();
        return;
      }
      _subscribe(uid);
    });
  }

  /// Stop watching [uid] and close its connection.
  void unwatch(String uid) => _dropPeer(uid);

  /// Start publishing [stream] to the room: tell the room, then offer to everyone we
  /// already know about. A second publish replaces the peers rather than patching them.
  void publish(Object stream, {Iterable<String> knownUids = const []}) {
    _localStream = stream;
    _publishing = true;
    socket.send('live:publish', {'roomId': _config.roomId});
    final targets = <String>{..._peers.keys, ...knownUids}
        .where((u) => u.isNotEmpty && u != _config.selfUid)
        .toList();
    for (final uid in targets) {
      _dropPeer(uid);
      _offerTo(uid, _entry(uid));
    }
  }

  /// Stop publishing and close every peer, as the site does.
  void unpublish() {
    _publishing = false;
    _localStream = null;
    for (final uid in _peers.keys.toList()) {
      _dropPeer(uid);
    }
    socket.send('live:unpublish', {'roomId': _config.roomId});
  }

  /// Close everything. The socket is not touched: it may still be in the room.
  void dispose() {
    _closed = true;
    for (final cancel in _cancels) {
      cancel();
    }
    _cancels.clear();
    for (final uid in _peers.keys.toList()) {
      _dropPeer(uid);
    }
    if (!_streams.isClosed) _streams.close();
  }

  _PeerEntry _entry(String uid) {
    final existing = _peers[uid];
    if (existing != null) return existing;
    final peer = _factory(_config.iceServers);
    final entry = _PeerEntry(peer);
    peer.onRemoteStream((stream) {
      if (!identical(_peers[uid], entry)) return;
      entry.streamArrived = true;
      entry.retry?.cancel();
      if (!_streams.isClosed) _streams.add((uid: uid, stream: stream));
    });
    peer.onIce((candidate) {
      if (!identical(_peers[uid], entry)) return;
      socket.send('webrtc:ice', {'roomId': _config.roomId, 'to': _int(uid), 'candidate': candidate});
    });
    _peers[uid] = entry;
    return entry;
  }

  void _subscribe(String uid) {
    socket.send('webrtc:subscribe', {
      'roomId': _config.roomId,
      'hostUid': _int(uid),
      'to': _int(uid),
    });
  }

  Future<void> _offerTo(String uid, _PeerEntry entry) async {
    if (_localStream == null) return;
    entry.localOfferOutstanding = true;
    try {
      await entry.peer.addLocalTracks(_localStream!);
      await entry.peer.capVideoBitrate(_config.videoBitrate);
      final offer = await entry.peer.createOffer();
      await entry.peer.setLocal(offer, type: 'offer');
      socket.send('webrtc:offer', {'roomId': _config.roomId, 'to': _int(uid), 'sdp': _sdpPayload(entry.peer, 'offer')});
    } catch (_) {
      entry.localOfferOutstanding = false;
      _dropPeer(uid);
    }
  }

  /// An offer arrived. If we hold a local offer for that peer, close it and start again
  /// on a fresh connection: that is the site's "close and re-offer" answer to the same
  /// problem its rollback solves.
  Future<void> _answer(String uid, String remoteSdp) async {
    var entry = _entry(uid);
    if (entry.localOfferOutstanding) {
      _dropPeer(uid);
      entry = _entry(uid);
    }
    try {
      await entry.peer.setRemote(remoteSdp, type: 'offer');
      await _flushIce(entry);
      if (_publishing && _localStream != null) {
        await entry.peer.addLocalTracks(_localStream!);
        await entry.peer.capVideoBitrate(_config.videoBitrate);
      }
      final answer = await entry.peer.createAnswer();
      await entry.peer.setLocal(answer, type: 'answer');
      socket.send('webrtc:answer', {'roomId': _config.roomId, 'to': _int(uid), 'sdp': _sdpPayload(entry.peer, 'answer')});
    } catch (_) {
      _dropPeer(uid);
    }
  }

  Future<void> _flushIce(_PeerEntry entry) async {
    final pending = List<Map<String, dynamic>>.from(entry.pendingIce);
    entry.pendingIce.clear();
    for (final candidate in pending) {
      try {
        await entry.peer.addIce(candidate);
      } catch (_) {/* ignore */}
    }
  }

  void _dropPeer(String uid) {
    final entry = _peers.remove(uid);
    if (entry == null) return;
    entry.retry?.cancel();
    entry.peer.close();
  }
}

class _PeerEntry {
  _PeerEntry(this.peer);
  final LivePeer peer;
  final pendingIce = <Map<String, dynamic>>[];
  Timer? retry;
  int tries = 0;
  bool localOfferOutstanding = false;
  bool watching = false;
  bool streamArrived = false;
}

String _s(dynamic v) => v == null ? '' : v.toString();
int _int(String v) => int.tryParse(v) ?? 0;

/// The description as it goes on the wire: the server relays whatever is here, and the
/// site sends the browser's own description object, so both a map and a bare string are
/// accepted on the way in.
String _sdpOf(dynamic sdp) {
  if (sdp is String) return sdp;
  if (sdp is Map) {
    final type = _s(sdp['type']);
    final raw = _s(sdp['sdp']);
    if (raw.isEmpty) return '';
    return type.isEmpty ? raw : '$type:$raw';
  }
  return '';
}

/// Our own description, in the shape the site's client reads: `{type, sdp}`.
Object _sdpPayload(LivePeer peer, String type) => {'type': type, 'sdp': peer.localSdp ?? ''};
