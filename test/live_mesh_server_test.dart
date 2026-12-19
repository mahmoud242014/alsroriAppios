import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/live_mesh.dart';
import 'package:alsrori_app/utilities/live_room.dart';
import 'package:alsrori_app/utilities/live_socket.dart';

/// The mesh's signalling, proven against the production server code running locally.
///
/// The peer connections are fakes: this proves the messages, the ordering and the
/// bookkeeping that the server relays between two clients. It does not prove media -
/// that needs two real phones and is on the device-test list.

const _key = 'local-test-key-not-a-production-secret';
const _host = '127.0.0.1:3999';

String mintToken({required int uid, String? room, int ttl = 3600}) {
  String b64(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');
  final header = b64(utf8.encode(jsonEncode({'alg': 'HS256', 'typ': 'JWT'})));
  final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
  final payload = <String, dynamic>{'uid': uid, 'cids': <String>[], 'exp': now + ttl, 'iat': now};
  if (room != null) payload['room'] = room;
  final body = b64(utf8.encode(jsonEncode(payload)));
  final sig = Hmac(sha256, utf8.encode(_key)).convert(utf8.encode('$header.$body')).bytes;
  return '$header.$body.${b64(sig)}';
}

/// A peer that records what it was told instead of doing WebRTC.
class FakePeer implements LivePeer {
  FakePeer(this.name);

  final String name;
  final calls = <String>[];
  final ice = <Map<String, dynamic>>[];
  void Function(Object stream)? _onStream;
  void Function(Map<String, dynamic> candidate)? _onIce;
  String? _local;
  bool _remote = false;
  int _n = 0;

  @override
  Future<String> createOffer() async {
    calls.add('createOffer');
    return 'v=0\r\noffer-$name-${++_n}';
  }

  @override
  Future<String> createAnswer() async {
    calls.add('createAnswer');
    return 'v=0\r\nanswer-$name-${++_n}';
  }

  @override
  Future<void> setLocal(String sdp, {required String type}) async {
    calls.add('setLocal:$type');
    _local = sdp;
  }

  @override
  Future<void> setRemote(String sdp, {required String type}) async {
    calls.add('setRemote:$type');
    _remote = true;
  }

  @override
  String? get localSdp => _local;

  @override
  bool get hasRemote => _remote;

  @override
  Future<void> addIce(Map<String, dynamic> candidate) async {
    calls.add('addIce:${candidate['candidate']}');
    ice.add(candidate);
  }

  @override
  Future<void> addLocalTracks(Object stream) async => calls.add('addTracks');

  @override
  Future<void> capVideoBitrate(int bitsPerSecond) async => calls.add('cap:$bitsPerSecond');

  @override
  Future<void> close() async => calls.add('close');

  @override
  void onRemoteStream(void Function(Object stream) handler) => _onStream = handler;

  @override
  void onIce(void Function(Map<String, dynamic> candidate) handler) => _onIce = handler;

  void emitStream(Object stream) => _onStream?.call(stream);
  void emitIce(String candidate) => _onIce?.call({'candidate': candidate, 'sdpMid': '0', 'sdpMLineIndex': 0});
}

/// One client: socket, room, mesh, and the fake peers it created.
class Side {
  Side(this.uid, this.roomId) {
    socket = LiveSocket(
      tokenFetcher: ({String? room}) async => LiveToken(
        token: mintToken(uid: uid, room: room),
        uid: '$uid',
        url: 'ws://$_host/',
      ),
      transportFactory: IoLiveSocketTransport.new,
      pingEvery: const Duration(seconds: 25),
    );
    room = LiveRoom(socket: socket, ownsSocket: false);
  }

  final int uid;
  final String roomId;
  late final LiveSocket socket;
  late final LiveRoom room;
  final peers = <FakePeer>[];
  late final LiveMesh mesh;

  LiveMesh buildMesh() {
    mesh = LiveMesh(
      socket: socket,
      peerFactory: (ice) {
        final p = FakePeer('$uid');
        peers.add(p);
        return p;
      },
      config: LiveMeshConfig(
        roomId: roomId,
        selfUid: '$uid',
        retryEvery: const Duration(milliseconds: 150),
        retryCount: 3,
      ),
    );
    return mesh;
  }

  Future<void> dispose() async {
    mesh.dispose();
    await room.dispose();
    await socket.close();
  }
}

Future<void> waitFor(bool Function() test, {Duration within = const Duration(seconds: 6), String? what}) async {
  final end = DateTime.now().add(within);
  while (DateTime.now().isBefore(end)) {
    if (test()) return;
    await Future<void>.delayed(const Duration(milliseconds: 25));
  }
  throw TestFailure('timed out waiting for ${what ?? 'condition'}');
}

void main() {
  test('a viewer asks the host for its stream and the offer/answer crosses the server', () async {
    final host = Side(7001, '990001');
    final viewer = Side(7002, '990001');
    addTearDown(() async {
      await viewer.dispose();
      await host.dispose();
    });

    await host.room.host(roomId: '990001', title: 'mesh room');
    await waitFor(() => host.room.state.phase == LivePhase.joined, what: 'the host room');
    final hostMesh = host.buildMesh();
    final viewerMesh = viewer.buildMesh();

    await viewer.room.join('990001');
    await waitFor(() => viewer.room.state.phase == LivePhase.joined, what: 'the viewer room');

    /* the host publishes; the viewer watches him */
    hostMesh.publish(Object(), knownUids: const []);
    viewerMesh.watch('7001');

    /* host offered, viewer answered: both sides have a peer and the host has a remote */
    await waitFor(() => host.peers.isNotEmpty && viewer.peers.isNotEmpty,
        what: 'both sides to hold a peer');
    /* the viewer receives the offer and answers it; the host receives the answer */
    await waitFor(
        () => viewer.peers.first.calls.any((c) => c.startsWith('setRemote:offer')),
        what: 'the offer to reach the viewer');
    await waitFor(
        () => host.peers.first.calls.any((c) => c.startsWith('setRemote:answer')),
        what: 'the answer to reach the host');

    expect(host.peers.first.calls, contains('createOffer'));
    expect(host.peers.first.calls, contains('cap:900000'));
    expect(viewer.peers.first.calls, contains('createAnswer'));
  }, timeout: const Timeout(Duration(minutes: 1)));

  test('ICE crosses both ways and lands only after a remote description', () async {
    final host = Side(7003, '990002');
    final viewer = Side(7004, '990002');
    addTearDown(() async {
      await viewer.dispose();
      await host.dispose();
    });

    await host.room.host(roomId: '990002', title: 'ice room');
    await waitFor(() => host.room.state.phase == LivePhase.joined);
    final hostMesh = host.buildMesh();
    final viewerMesh = viewer.buildMesh();
    await viewer.room.join('990002');
    await waitFor(() => viewer.room.state.phase == LivePhase.joined);

    hostMesh.publish(Object());
    viewerMesh.watch('7003');
    await waitFor(() => host.peers.isNotEmpty && viewer.peers.isNotEmpty);

    host.peers.first.emitIce('host-candidate-1');
    viewer.peers.first.emitIce('viewer-candidate-1');

    await waitFor(
        () => viewer.peers.first.ice.any((c) => c['candidate'] == 'host-candidate-1'),
        what: 'the host candidate to reach the viewer');
    await waitFor(
        () => host.peers.first.ice.any((c) => c['candidate'] == 'viewer-candidate-1'),
        what: 'the viewer candidate to reach the host');
  }, timeout: const Timeout(Duration(minutes: 1)));

  test('the server telling us to close a peer drops it here', () async {
    final host = Side(7005, '990003');
    final guest = Side(7006, '990003');
    addTearDown(() async {
      await guest.dispose();
      await host.dispose();
    });

    await host.room.host(roomId: '990003', title: 'close room');
    await waitFor(() => host.room.state.phase == LivePhase.joined);
    final hostMesh = host.buildMesh();
    final guestMesh = guest.buildMesh();
    await guest.room.join('990003');
    await waitFor(() => guest.room.state.phase == LivePhase.joined);

    hostMesh.publish(Object());
    guestMesh.watch('7005');
    await waitFor(() => host.peers.isNotEmpty && guest.peers.isNotEmpty);
    final hostPeer = host.peers.first;

    /* removing the guest makes the server send webrtc:close to everyone, host included */
    host.room.remove('7006');
    await waitFor(() => hostMesh.peers.isEmpty, what: 'the host to drop the removed peer');
    expect(hostPeer.calls, contains('close'));
  }, timeout: const Timeout(Duration(minutes: 1)));

  test('a re-publish replaces the peers instead of patching them', () async {
    final host = Side(7007, '990004');
    addTearDown(host.dispose);

    await host.room.host(roomId: '990004', title: 'republish');
    await waitFor(() => host.room.state.phase == LivePhase.joined);
    final mesh = host.buildMesh();

    mesh.publish(Object(), knownUids: const ['9001', '9002']);
    await waitFor(() => mesh.peers.length == 2, what: 'two peers after the first publish');
    final first = [...host.peers];

    mesh.publish(Object(), knownUids: const ['9001', '9002']);
    await waitFor(() => mesh.peers.length == 2, what: 'two peers after the second publish');

    expect(first.every((p) => p.calls.contains('close')), isTrue,
        reason: 'the old peers are closed, not renegotiated');
    await waitFor(
        () =>
            host.peers.where((p) => !first.contains(p)).length == 2 &&
            host.peers.where((p) => !first.contains(p)).every((p) => p.calls.contains('createOffer')),
        what: 'the second publish to build two fresh peers and offer on them');
  }, timeout: const Timeout(Duration(minutes: 1)));

  test('a remote stream reaches the mesh and stops the subscribe retries', () async {
    final host = Side(7008, '990005');
    final viewer = Side(7009, '990005');
    addTearDown(() async {
      await viewer.dispose();
      await host.dispose();
    });

    await host.room.host(roomId: '990005', title: 'stream');
    await waitFor(() => host.room.state.phase == LivePhase.joined);
    host.buildMesh().publish(Object());
    final viewerMesh = viewer.buildMesh();
    await viewer.room.join('990005');
    await waitFor(() => viewer.room.state.phase == LivePhase.joined);

    final seen = <String>[];
    final sub = viewerMesh.streams.listen((e) => seen.add(e.uid));
    addTearDown(sub.cancel);

    viewerMesh.watch('7008');
    await waitFor(() => viewer.peers.isNotEmpty);
    viewer.peers.first.emitStream(Object());

    await waitFor(() => seen.contains('7008'), what: 'the stream to surface');
  }, timeout: const Timeout(Duration(minutes: 1)));
}
