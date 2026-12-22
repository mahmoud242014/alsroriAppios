import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/call_socket.dart';
import 'package:alsrori_app/utilities/call_socket_engine.dart';
import 'package:alsrori_app/utilities/live_mesh.dart';
import 'package:alsrori_app/utilities/live_socket.dart';

/// What a call is given to get through a network, and proof that the engine hands it over.
///
/// A peer with no ICE servers can only offer host candidates, which connects on one network
/// and fails across NAT. The site's own client says the same in its header comment, and its
/// page ships the list this file checks.

class _FakeTransport implements LiveSocketTransport {
  final _in = StreamController<Map<String, dynamic>>.broadcast();
  final sent = <String>[];

  @override
  Stream<Map<String, dynamic>> get messages => _in.stream;

  @override
  Future<void> connect(Uri url) async {}

  @override
  void send(String text) => sent.add(text);

  @override
  void setPingInterval(Duration? every) {}

  @override
  Future<void> close() async => _in.close();
}

class _RecordingPeer implements LivePeer {
  final calls = <String>[];

  @override
  Future<String> createOffer() async {
    calls.add('createOffer');
    return 'v=0\r\noffer';
  }

  @override
  Future<String> createAnswer() async => 'v=0\r\nanswer';

  @override
  Future<void> setLocal(String sdp, {required String type}) async {}

  @override
  Future<void> setRemote(String sdp, {required String type}) async {}

  @override
  Future<void> addLocalTracks(Object stream) async {}

  @override
  Future<void> addIce(Map<String, dynamic> candidate) async {}

  @override
  Future<void> capVideoBitrate(int bitsPerSecond) async {}

  @override
  String? get localSdp => null;

  @override
  bool get hasRemote => false;

  @override
  void onRemoteStream(void Function(Object stream) handler) {}

  @override
  void onIce(void Function(Map<String, dynamic> candidate) handler) {}

  @override
  Future<void> close() async {}
}

void main() {
  test('a call is offered the same ICE servers the site ships', () {
    final urls = callIceServers.map((e) => '${e['urls']}').toList();
    expect(urls, contains('stun:stun.l.google.com:19302'));
    expect(urls, contains('stun:stun1.l.google.com:19302'));
    expect(urls, contains('stun:stun.cloudflare.com:3478'));
    /* TURN is not in the list yet: without it a call fails on the phone networks that need a
       relay. This is the assertion that will change when the TURN credential lands, and it is
       here so nobody believes calls are ready while it is missing. */
    expect(urls.where((u) => u.startsWith('turn')), isEmpty);
  });

  test('the peer connection is built with those servers, not with an empty list', () async {
    final transport = _FakeTransport();
    final socket = LiveSocket(
      tokenFetcher: ({String? room}) async =>
          const LiveToken(token: 'tok', uid: '42', expiresIn: 3600),
      transportFactory: () => transport,
    );

    List<Map<String, dynamic>>? given;
    final call = SocketCall(
      socket: socket,
      iceServers: callIceServers,
      peerFactory: (servers) {
        given = servers;
        return _RecordingPeer();
      },
      getMedia: (_) async => null,
    );

    await call.start(uid: '77', id: 'c1', video: false);

    expect(given, isNotNull);
    expect(given, hasLength(callIceServers.length));
    expect(given!.first['urls'], callIceServers.first['urls']);

    await call.dispose();
    await socket.close();
  });
}
