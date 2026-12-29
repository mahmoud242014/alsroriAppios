import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/live_socket.dart';

/// The call screen has to be able to say what the socket really did: which URL it opened, whether
/// the server answered it, and why it ended. A local socket object that the server never greeted
/// is exactly the state that made a dead call look alive.
class _Fake implements LiveSocketTransport {
  final _in = StreamController<Map<String, dynamic>>.broadcast();
  Uri? url;
  @override
  Stream<Map<String, dynamic>> get messages => _in.stream;
  @override
  Future<void> connect(Uri u) async => url = u;
  @override
  void send(String text) {}
  @override
  void setPingInterval(Duration? every) {}
  @override
  Future<void> close() async {}
  void push(Map<String, dynamic> m) => _in.add(m);
  void drop() => _in.close();
}

void main() {
  test('the URL that was opened is recorded with the token masked, and the greeting is the open',
      () async {
    final transport = _Fake();
    final log = <String>[];
    final socket = LiveSocket(
      tokenFetcher: ({String? room}) async => const LiveToken(token: 'secret-token', uid: '42'),
      transportFactory: () => transport,
    );
    socket.onLog = log.add;

    await socket.connect();

    expect(socket.urlOpened, 'wss://live.alsrori.com/?token=***');
    expect(socket.urlOpened, isNot(contains('secret-token')),
        reason: 'the log is copied off the phone, so the token never goes into it');
    expect(socket.greeted, isFalse,
        reason: 'a socket the server has not answered is not a socket the other side can reach');
    expect(log.any((l) => l.startsWith('socket: opening')), isTrue);

    transport.push({'type': 'hello', 'uid': '42', 'sid': 'sid-9'});
    await Future<void>.delayed(Duration.zero);

    expect(socket.greeted, isTrue);
    expect(log.any((l) => l.contains('server hello uid=42 sid=sid-9')), isTrue);
    await socket.close();
  });

  test('a drop is written down with its reason', () async {
    final transport = _Fake();
    final log = <String>[];
    final socket = LiveSocket(
      tokenFetcher: ({String? room}) async => const LiveToken(token: 't', uid: '1'),
      transportFactory: () => transport,
    );
    socket.onLog = log.add;
    await socket.connect();
    transport.drop();
    await Future<void>.delayed(Duration.zero);
    expect(socket.closeInfo, isNotEmpty);
    expect(log.any((l) => l.startsWith('socket: ')), isTrue);
    await socket.close();
  });

  test('a socket the server never greets is treated as dead, not left looking open', () async {
    final transport = _Fake();
    final log = <String>[];
    final socket = LiveSocket(
      tokenFetcher: ({String? room}) async => const LiveToken(token: 't', uid: '1'),
      transportFactory: () => transport,
    )..helloTimeout = const Duration(milliseconds: 30);
    socket.onLog = log.add;
    await socket.connect();
    expect(socket.isOpen, isTrue, reason: 'the handshake did land');
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(socket.greeted, isFalse);
    expect(socket.closeInfo, contains('no hello'),
        reason: 'a socket with no hello is a socket nobody can route to');
    expect(socket.isOpen, isFalse);
  });
}
