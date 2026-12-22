import 'dart:async';

import 'package:flutter/foundation.dart';

import 'live_api.dart';
import 'live_engine.dart';
import 'live_mesh.dart';
import 'live_mesh_rtc.dart';
import 'live_room.dart' as wire;
import 'live_socket.dart';

/// A viewer authenticates once per socket connection and watches each approved publisher separately.
/// Socket room membership, not the existence of a profile tile, decides whom to subscribe to.
class LiveRtcViewer extends ChangeNotifier {
  LiveRtcViewer(this.postId, {
    Future<LiveRtcCredentials> Function(String)? fetch,
    LiveSocketTransport Function()? transport,
    LivePeerFactory? peerFactory,
  }) : _makePeer = peerFactory ?? ((ice) => RtcLivePeer(ice, videoTracksOnly: true)) {
    _socket = LiveSocket(transportFactory: transport, tokenFetcher: ({room}) async {
      final credentials = await (fetch ?? LiveApi.rtc)(postId);
      if (_disposed) throw StateError('Viewer closed');
      _credentials = credentials;
      return credentials.socketToken;
    });
    room = wire.LiveRoom(socket: _socket);
    _rosterSub = room.states.listen(_sync);
    _socketSub = _socket.states.listen((state) {
      if (state == LiveSocketState.closed) _reset();
    });
    _cancelRole = _socket.on('live:role', (message) {
      final value = message['role'];
      if (value != 'guest' && value != 'viewer') return;
      _liveRoleIsGuest = value == 'guest';
      _sync(room.state, roleChanged: true);
    });
    _cancelRoster = _socket.on('live:roster', (message) {
      final viewers = message['viewers'];
      if (viewers is! List) return;
      for (final row in viewers.whereType<Map>()) {
        if ('${row['uid'] ?? ''}' != selfUid) continue;
        final role = row['role'];
        if (role != 'guest' && role != 'viewer' && role != 'host') return;
        final isGuest = role == 'guest';
        if (_liveRoleIsGuest != isGuest) {
          _liveRoleIsGuest = isGuest;
          _sync(room.state, roleChanged: true);
        }
        return;
      }
    });
    _cancelClose = _socket.on('webrtc:close', (message) {
      final uid = '${message['uid'] ?? ''}';
      _wanted.remove(uid);
      if (_streams.remove(uid) != null && !_disposed) notifyListeners();
    });
  }

  final String postId;
  final LivePeerFactory _makePeer;
  late final LiveSocket _socket;
  late final wire.LiveRoom room;
  late final StreamSubscription<wire.LiveRoomState> _rosterSub;
  late final StreamSubscription<LiveSocketState> _socketSub;
  late final VoidCallback _cancelClose;
  late final VoidCallback _cancelRole;
  late final VoidCallback _cancelRoster;
  LiveRtcCredentials? _credentials;
  LiveMesh? _mesh;

  /// Where the picture goes when the room is on the site's SFU. Set, the viewer keeps the room,
  /// the roster and the roles - which is all the site's own client keeps too - and the media is the
  /// engine's business instead of a mesh of peers.
  LiveEngine? mediaEngine;
  StreamSubscription<({String uid, Object stream})>? _mediaSub;
  final _wanted = <String>{};
  final _streams = <String, Object>{};
  bool _disposed = false;
  bool _joined = false;
  bool _approvedOnOpen = false;
  bool? _liveRoleIsGuest;
  Object? _camera;
  String get selfUid => _credentials?.socketToken.uid ?? '';
  bool get guestCanPublish => _joined && (_liveRoleIsGuest ?? _approvedOnOpen);
  bool get publishing => _camera != null;

  void seedGuestApproval(bool accepted) {
    _approvedOnOpen = accepted;
  }

  Object? streamFor(String uid) => uid == selfUid ? _camera : _streams[uid];

  bool publishGuestCamera(Object stream) {
    final engine = mediaEngine;
    if (engine != null) {
      if (_disposed || !guestCanPublish) return false;
      _camera = stream;
      engine.startPublishing().catchError((Object e) {
        debugPrint('live: sfu publish failed room=$postId: $e');
      });
      notifyListeners();
      return true;
    }
    final mesh = _mesh;
    if (_disposed || !guestCanPublish || mesh == null) return false;
    _camera = stream;
    _streams.clear();
    // Include the full roster: the host and the watchers that subscribed before capture began.
    mesh.publish(stream, knownUids: {room.state.hostUid, ...room.state.members.map((member) => member.uid)});
    notifyListeners();
    return true;
  }

  void stopGuestCamera() {
    if (_camera == null) return;
    _camera = null;
    final engine = mediaEngine;
    if (engine != null) {
      /* the call that actually stops the publish: awaited, and a failure is logged rather than
         swallowed, because a handed-over host that keeps publishing is the bug the site had */
      engine.stopPublishing().catchError((Object e) {
        debugPrint('live: sfu unpublish failed room=$postId: $e');
      });
      notifyListeners();
      return;
    }
    _mesh?.unpublish();
    // Unpublishing closes peers. Retain our seat and restore incoming video subscriptions.
    _wanted.clear();
    _streams.clear();
    _sync(room.state, roleChanged: true);
  }

  Future<void> join() async {
    // Subscribe before sending the join, so an immediate reply cannot be lost.
    final result = room.states.firstWhere((state) => const {
      wire.LivePhase.joined, wire.LivePhase.waiting, wire.LivePhase.removed, wire.LivePhase.ended,
    }.contains(state.phase));
    final state = await Future.wait<Object?>([
      room.join(postId).then<Object?>((_) => null),
      result,
    ], eagerError: true).timeout(const Duration(seconds: 12));
    if ((state[1] as wire.LiveRoomState).phase != wire.LivePhase.joined) {
      throw StateError('RTC room did not admit this viewer');
    }
  }

  void _sync(wire.LiveRoomState state, {bool roleChanged = false}) {
    if (_disposed || !_socket.isOpen) return;
    if (state.phase != wire.LivePhase.joined || state.roomId != postId) {
      _reset();
      return;
    }
    final credentials = _credentials;
    if (credentials == null) return;
    final firstJoin = !_joined;
    _joined = true;
    if (firstJoin) room.who();
    if (!guestCanPublish && _camera != null) {
      stopGuestCamera();
      return;
    }
    final self = credentials.socketToken.uid;
    final wanted = {state.hostUid, ...state.guestUids}..removeAll(['', self]);
    if (mediaEngine != null) {
      /* the engine discovers publishers from the SFU itself; the room only decides the roles */
      if (roleChanged || firstJoin) notifyListeners();
      return;
    }
    final mesh = _mesh ??= _openMesh(credentials);
    var changed = roleChanged || firstJoin;
    for (final uid in _wanted.difference(wanted)) {
      mesh.unwatch(uid);
      if (_streams.remove(uid) != null) changed = true;
    }
    for (final uid in wanted.difference(_wanted)) {
      mesh.watch(uid);
    }
    _wanted
      ..clear()
      ..addAll(wanted);
    if (changed) notifyListeners();
  }

  LiveMesh _openMesh(LiveRtcCredentials credentials) {
    final mesh = LiveMesh(socket: _socket, peerFactory: _makePeer, config: LiveMeshConfig(
      roomId: postId,
      selfUid: credentials.socketToken.uid,
      iceServers: credentials.iceServers,
    ));
    _mediaSub = mesh.streams.listen((event) {
      if (_disposed || _mesh != mesh || !_wanted.contains(event.uid)) return;
      _streams[event.uid] = event.stream;
      notifyListeners();
    });
    return mesh;
  }

  void _reset() {
    final needsUpdate = _joined || _streams.isNotEmpty || _camera != null;
    _joined = false;
    _liveRoleIsGuest = null;
    _camera = null;
    _mediaSub?.cancel();
    _mediaSub = null;
    _mesh?.dispose();
    _mesh = null;
    _wanted.clear();
    _streams.clear();
    if (needsUpdate && !_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _cancelClose();
    _cancelRole();
    _cancelRoster();
    _rosterSub.cancel();
    _socketSub.cancel();
    _reset();
    if (_socket.isOpen) room.leave();
    unawaited(room.dispose());
    super.dispose();
  }
}
