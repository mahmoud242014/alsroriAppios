import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/call_socket.dart';
import 'package:alsrori_app/utilities/live_mesh.dart';
import 'package:alsrori_app/utilities/live_socket.dart';

/// The call's grace window and its ICE restart, proven without a network.
///
/// A phone that switches between Wi-Fi and mobile data drops its connection for a few seconds.
/// The site's own client waits eight seconds and then renews the ICE credentials, twice, before it
/// gives up. These tests drive the same states by hand and read what the signalling did.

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

class _Peer implements LivePeer {
  int offers = 0;

  @override
  Future<String> createOffer() async {
    offers++;
    return 'v=0\r\noffer-$offers';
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

Object? jsonDecodeShim(String text) => _json(text);

Object? _json(String text) => (const _J()).parse(text);

class _J {
  const _J();
  Object? parse(String text) => jsonDecodeReal(text);
}

Object? jsonDecodeReal(String text) => throw UnimplementedError();

void main() {
  test('a drop waits, then renews the ICE credentials, and the offer goes out', () async {
    final transport = _FakeTransport();
    final socket = LiveSocket(
      tokenFetcher: ({String? room}) async =>
          const LiveToken(token: 'tok', uid: '42', expiresIn: 3600),
      transportFactory: () => transport,
    );
    final states = StreamController<String>.broadcast();
    final lines = <String>[];
    var restarts = 0;

    final call = SocketCall(
      socket: socket,
      peerFactory: (_) => _Peer(),
      getMedia: (_) async => null,
      peerStates: states.stream,
      log: lines.add,
      graceWindow: const Duration(milliseconds: 40),
      restartOffer: () async {
        restarts++;
        return 'v=0\r\nrestart-$restarts';
      },
    );
    await call.start(uid: '77', id: 'c1', video: false);

    states.add('disconnected');
    await Future<void>.delayed(const Duration(milliseconds: 80));

    expect(restarts, 1, reason: 'the drop should have renewed the ICE credentials once');
    expect(lines, contains('ice: disconnected'));
    expect(lines, contains('ice: restart 1'));

    await call.dispose();
    await states.close();
    await socket.close();
  });

  test('coming back inside the window says nothing and renews nothing', () async {
    final transport = _FakeTransport();
    final socket = LiveSocket(
      tokenFetcher: ({String? room}) async =>
          const LiveToken(token: 'tok', uid: '42', expiresIn: 3600),
      transportFactory: () => transport,
    );
    final states = StreamController<String>.broadcast();
    var restarts = 0;

    final call = SocketCall(
      socket: socket,
      peerFactory: (_) => _Peer(),
      getMedia: (_) async => null,
      peerStates: states.stream,
      graceWindow: const Duration(milliseconds: 60),
      restartOffer: () async {
        restarts++;
        return 'v=0\r\nrestart';
      },
    );
    await call.start(uid: '77', id: 'c1', video: false);

    states.add('disconnected');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    states.add('connected');
    await Future<void>.delayed(const Duration(milliseconds: 90));

    expect(restarts, 0);

    await call.dispose();
    await states.close();
    await socket.close();
  });

  test('a failed connection renews at once, and the third attempt gives up and ends the call',
      () async {
    final transport = _FakeTransport();
    final socket = LiveSocket(
      tokenFetcher: ({String? room}) async =>
          const LiveToken(token: 'tok', uid: '42', expiresIn: 3600),
      transportFactory: () => transport,
    );
    final states = StreamController<String>.broadcast();
    final lines = <String>[];
    var restarts = 0;

    final call = SocketCall(
      socket: socket,
      peerFactory: (_) => _Peer(),
      getMedia: (_) async => null,
      peerStates: states.stream,
      log: lines.add,
      graceWindow: const Duration(milliseconds: 30),
      restartOffer: () async {
        restarts++;
        return 'v=0\r\nrestart-$restarts';
      },
    );
    await call.start(uid: '77', id: 'c1', video: false);

    states.add('failed');
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(restarts, 1, reason: 'failed does not wait for the grace window');

    states.add('failed');
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(restarts, 2);

    states.add('failed');
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(lines, contains('ice: gave up'));
    expect(call.state, SocketCallState.ended);

    await call.dispose();
    await states.close();
    await socket.close();
  });
}
