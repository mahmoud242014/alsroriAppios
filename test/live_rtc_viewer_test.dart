import 'dart:async';
import 'dart:convert';

import 'package:alsrori_app/utilities/live_api.dart';
import 'package:alsrori_app/utilities/live_mesh.dart';
import 'package:alsrori_app/utilities/live_rtc_viewer.dart';
import 'package:alsrori_app/utilities/live_socket.dart';
import 'package:flutter_test/flutter_test.dart';

class _Transport implements LiveSocketTransport {
  final input = StreamController<Map<String, dynamic>>.broadcast();
  final sent = <Map>[];
  @override
  Stream<Map<String, dynamic>> get messages => input.stream;
  @override
  Future<void> connect(Uri _) async => input.add({'type': 'hello', 'uid': 30});
  @override
  Future<void> close() => input.close();
  @override
  void send(String text) => sent.add(jsonDecode(text) as Map);
  @override
  void setPingInterval(Duration? _) {}
}

class _Peer implements LivePeer {
  late void Function(Object) remote;
  bool closed = false;
  @override
  bool hasRemote = false;
  @override
  String? localSdp;
  @override
  Future<String> createOffer() async => 'offer';
  @override
  Future<String> createAnswer() async => 'answer';
  @override
  Future<void> setLocal(String sdp, {required String type}) async => localSdp = sdp;
  @override
  Future<void> setRemote(String sdp, {required String type}) async => hasRemote = true;
  @override
  Future<void> addIce(Map<String, dynamic> _) async {}
  @override
  Future<void> addLocalTracks(Object _) async {}
  @override
  Future<void> capVideoBitrate(int _) async {}
  @override
  Future<void> close() async => closed = true;
  @override
  void onRemoteStream(void Function(Object) handler) => remote = handler;
  @override
  void onIce(void Function(Map<String, dynamic>) _) {}
}

void main() {
  test('one stream per participant and only joined, approved publishers get subscribed', () async {
    final transport = _Transport();
    final peers = <_Peer>[];
    final viewer = LiveRtcViewer('77', transport: () => transport,
      fetch: (_) async => const LiveRtcCredentials(LiveToken(token: 'test', uid: '30'), []),
      peerFactory: (_) {
        final peer = _Peer();
        peers.add(peer);
        return peer;
      },
    );
    addTearDown(viewer.dispose);
    final join = viewer.join();
    await Future<void>.delayed(Duration.zero);
    expect(transport.sent.single['type'], 'live:join');
    expect(peers, isEmpty);
    transport.input.add({'type': 'live:joined', 'roomId': '77', 'hostUid': 10, 'viewers': [10, 20, 30, 40]});
    await join;
    expect(transport.sent.any((m) => m['type'] == 'live:who'), isTrue);
    transport.input.add({'type': 'live:roster', 'hostUid': 10, 'viewers': [
      {'uid': 10, 'role': 'host'}, {'uid': 20, 'role': 'guest'},
      {'uid': 30, 'role': 'viewer'}, {'uid': 40, 'role': 'viewer'},
    ]});
    await Future<void>.delayed(Duration.zero);
    expect(transport.sent.where((m) => m['type'] == 'webrtc:subscribe').map((m) => m['to']), [10, 20]);
    final host = Object(), guest = Object();
    peers[1].remote(guest);
    peers[0].remote(host);
    await Future<void>.delayed(Duration.zero);
    expect(viewer.streamFor('10'), same(host));
    expect(viewer.streamFor('20'), same(guest));
    transport.input.add({'type': 'live:viewer_left', 'uid': 20});
    await Future<void>.delayed(Duration.zero);
    expect(viewer.streamFor('20'), isNull);
    expect(peers[1].closed, isTrue);
    expect(viewer.streamFor('10'), same(host));
  });
  test('an accepted guest cold-open can publish without a role event; demotion stops it', () async {
    final transport = _Transport();
    final viewer = LiveRtcViewer('77', transport: () => transport,
      fetch: (_) async => const LiveRtcCredentials(LiveToken(token: 'test', uid: '30'), []),
      peerFactory: (_) => _Peer(),
    );
    addTearDown(viewer.dispose);
    viewer.seedGuestApproval(true);
    expect(viewer.guestCanPublish, isFalse, reason: 'the socket still has to admit us');
    final join = viewer.join();
    await Future<void>.delayed(Duration.zero);
    transport.input.add({'type': 'live:joined', 'roomId': '77', 'hostUid': 10, 'viewers': [10, 30]});
    await join;
    expect(viewer.guestCanPublish, isTrue);
    final camera = Object();
    expect(viewer.publishGuestCamera(camera), isTrue);
    expect(viewer.streamFor('30'), same(camera));
    final publish = transport.sent.singleWhere((m) => m['type'] == 'live:publish');
    expect(publish, {'type': 'live:publish', 'roomId': '77'});
    transport.input.add({'type': 'live:role', 'role': 'viewer'});
    await Future<void>.delayed(Duration.zero);
    expect(viewer.guestCanPublish, isFalse);
    expect(viewer.streamFor('30'), isNull);
    expect(transport.sent.any((m) => m['type'] == 'live:unpublish'), isTrue);
  });

  test('the live roster can correct a stale initial approval without a role event', () async {
    final transport = _Transport();
    final viewer = LiveRtcViewer('77', transport: () => transport,
      fetch: (_) async => const LiveRtcCredentials(LiveToken(token: 'test', uid: '30'), []),
      peerFactory: (_) => _Peer(),
    );
    addTearDown(viewer.dispose);
    viewer.seedGuestApproval(true);
    final join = viewer.join();
    await Future<void>.delayed(Duration.zero);
    transport.input.add({'type': 'live:joined', 'roomId': '77', 'hostUid': 10, 'viewers': [10, 30]});
    await join;
    transport.input.add({'type': 'live:roster', 'hostUid': 10, 'viewers': [
      {'uid': 10, 'role': 'host'}, {'uid': 30, 'role': 'viewer'},
    ]});
    await Future<void>.delayed(Duration.zero);
    expect(viewer.guestCanPublish, isFalse);
    expect(viewer.publishGuestCamera(Object()), isFalse);
    expect(transport.sent.any((m) => m['type'] == 'live:publish'), isFalse);
  });

}
