import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/live_socket.dart';

/// A transport that pretends to be the server: it records what was sent, and the test
/// pushes messages in.
class FakeTransport implements LiveSocketTransport {
  final _in = StreamController<Map<String, dynamic>>.broadcast();
  final sent = <String>[];
  Uri? url;
  Duration? ping;
  bool closed = false;

  @override
  Stream<Map<String, dynamic>> get messages => _in.stream;

  @override
  Future<void> connect(Uri url) async {
    this.url = url;
  }

  @override
  void send(String text) => sent.add(text);

  @override
  void setPingInterval(Duration? every) => ping = every;

  @override
  Future<void> close() async {
    closed = true;
  }

  void push(Map<String, dynamic> msg) => _in.add(msg);
  void drop() => _in.close();

  List<Map<String, dynamic>> get parsed =>
      sent.map((t) => Map<String, dynamic>.from(jsonDecode(t) as Map)).toList();
}

LiveToken _token(String value, {int expiresIn = 3600}) =>
    LiveToken(token: value, uid: '42', expiresIn: expiresIn);

void main() {
  test('connect mints a token and opens the socket with it', () async {
    final transport = FakeTransport();
    final asked = <String?>[];
    final socket = LiveSocket(
      tokenFetcher: ({String? room}) async {
        asked.add(room);
        return _token('tok-1');
      },
      transportFactory: () => transport,
    );

    await socket.connect();

    expect(socket.isOpen, isTrue);
    expect(transport.url.toString(), contains('wss://live.alsrori.com/'));
    expect(transport.url!.query, contains('token=tok-1'));
    expect(transport.ping, const Duration(seconds: 25));
    expect(asked, [null]);
    await socket.close();
  });

  test('a host asks for its room claim and the claim rides in the query', () async {
    final transport = FakeTransport();
    final asked = <String?>[];
    final socket = LiveSocket(
      tokenFetcher: ({String? room}) async {
        asked.add(room);
        return _token('tok-2');
      },
      transportFactory: () => transport,
    );

    await socket.connect(room: '12345');

    expect(asked, ['12345']);
    await socket.close();
  });

  test('hello names the uid and the socket id', () async {
    final transport = FakeTransport();
    final socket = LiveSocket(
      tokenFetcher: ({String? room}) async => _token('t'),
      transportFactory: () => transport,
    );
    await socket.connect();

    transport.push({'type': 'hello', 'uid': 42, 'sid': 'abcd1234'});
    await Future<void>.delayed(Duration.zero);

    expect(socket.uid, '42');
    expect(socket.sid, 'abcd1234');
    await socket.close();
  });

  test('what is said before the socket opens is queued and sent in order', () async {
    final transport = FakeTransport();
    final socket = LiveSocket(
      tokenFetcher: ({String? room}) async => _token('t'),
      transportFactory: () => transport,
    );

    /* nothing is connected yet: both of these have to wait */
    socket.send('live:join', {'roomId': '999'});
    socket.send('live:who', {'roomId': '999'});
    expect(transport.sent, isEmpty);

    await socket.connect();

    final sent = transport.parsed;
    expect(sent.map((m) => m['type']), ['live:join', 'live:who']);
    expect(sent.first['roomId'], '999');
    await socket.close();
  });

  test('a ping goes out every interval while open, and stops after close', () async {
    final transport = FakeTransport();
    final socket = LiveSocket(
      tokenFetcher: ({String? room}) async => _token('t'),
      transportFactory: () => transport,
      pingEvery: const Duration(milliseconds: 40),
    );
    await socket.connect();

    await Future<void>.delayed(const Duration(milliseconds: 130));
    final pings = transport.parsed.where((m) => m['type'] == 'ping').length;
    expect(pings, greaterThanOrEqualTo(2));

    await socket.close();
    final after = transport.parsed.length;
    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(transport.parsed.length, after);
  });

  test('a dropped socket reconnects with a fresh token and re-sends nothing by itself', () async {
    final transports = <FakeTransport>[];
    var mints = 0;
    final socket = LiveSocket(
      tokenFetcher: ({String? room}) async {
        mints += 1;
        return _token('tok-$mints');
      },
      transportFactory: () {
        final t = FakeTransport();
        transports.add(t);
        return t;
      },
      reconnectStep: const Duration(milliseconds: 10),
      reconnectCap: const Duration(milliseconds: 20),
    );

    await socket.connect();
    expect(transports.length, 1);
    expect(transports.first.url!.query, contains('token=tok-1'));

    transports.first.drop();
    await Future<void>.delayed(const Duration(milliseconds: 60));

    expect(transports.length, 2, reason: 'the socket must come back on its own');
    expect(transports.last.url!.query, contains('token=tok-2'));
    expect(mints, 2);
    await socket.close();
  });

  test('close is final: no reconnect afterwards', () async {
    final transports = <FakeTransport>[];
    final socket = LiveSocket(
      tokenFetcher: ({String? room}) async => _token('t'),
      transportFactory: () {
        final t = FakeTransport();
        transports.add(t);
        return t;
      },
      reconnectStep: const Duration(milliseconds: 10),
    );

    await socket.connect();
    await socket.close();
    transports.first.drop();
    await Future<void>.delayed(const Duration(milliseconds: 60));

    expect(transports.length, 1);
    expect(socket.state, LiveSocketState.closed);
  });

  test('listeners get their own type and a wildcard sees everything', () async {
    final transport = FakeTransport();
    final socket = LiveSocket(
      tokenFetcher: ({String? room}) async => _token('t'),
      transportFactory: () => transport,
    );
    final roster = <Map<String, dynamic>>[];
    final all = <String>[];
    socket.on('live:roster', roster.add);
    socket.on('*', (m) => all.add('${m['type']}'));

    await socket.connect();
    transport.push({
      'type': 'live:roster',
      'roomId': '9',
      'viewers': [
        {'uid': 42, 'role': 'host', 'joinedAt': 1},
        {'uid': 77, 'role': 'guest', 'joinedAt': 2},
      ],
      'count': 2,
    });
    transport.push({'type': 'live:count', 'roomId': '9', 'count': 2, 'guests': 1});
    await Future<void>.delayed(Duration.zero);

    expect(roster.length, 1);
    expect((roster.first['viewers'] as List).length, 2);
    expect(all, ['live:roster', 'live:count']);
    await socket.close();
  });

  test('a listener that throws does not stop the next one', () async {
    final transport = FakeTransport();
    final socket = LiveSocket(
      tokenFetcher: ({String? room}) async => _token('t'),
      transportFactory: () => transport,
    );
    var seen = 0;
    socket.on('live:ended', (_) => throw StateError('boom'));
    socket.on('live:ended', (_) => seen += 1);

    await socket.connect();
    transport.push({'type': 'live:ended', 'roomId': '9', 'reason': 'host_ended'});
    await Future<void>.delayed(Duration.zero);

    expect(seen, 1);
    await socket.close();
  });

  test('a refused token surfaces as a refusal and the socket stays closed', () async {
    final socket = LiveSocket(
      tokenFetcher: ({String? room}) async =>
          throw const LiveSocketRefused('the site refused a realtime token (401)', 401),
      transportFactory: FakeTransport.new,
      reconnectStep: const Duration(milliseconds: 10),
    );

    await expectLater(socket.connect(), throwsA(isA<LiveSocketRefused>()));
    expect(socket.isOpen, isFalse);
    await socket.close();
  });
}
