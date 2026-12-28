import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/live_room_announcer.dart';
import 'package:alsrori_app/utilities/live_socket.dart';

/// The room exists on the site's realtime server only after this side says so.
///
/// A real host published to the SFU and every viewer was answered
/// `{"ev":"join_denied","uid":26,"room":"610","reason":"ended"}`: the server's own list of rooms had
/// never heard of 610, because nothing sent `live:create`. These cases pin the message, the wait for
/// its answer, the one retry when the server says it has no such room, and the re-announce after a
/// reconnect.

class _Transport implements LiveSocketTransport {
  final sent = <String>[];
  final _out = StreamController<Map<String, dynamic>>.broadcast();

  @override
  Stream<Map<String, dynamic>> get messages => _out.stream;

  @override
  Future<void> connect(Uri url) async {}

  @override
  void send(String text) => sent.add(text);

  @override
  void setPingInterval(Duration? every) {}

  @override
  Future<void> close() async {}

  void push(Map<String, dynamic> message) => _out.add(message);
}

LiveSocket socketOn(_Transport transport) => LiveSocket(
      transportFactory: () => transport,
      tokenFetcher: ({String? room}) async =>
          const LiveToken(token: 'tok', uid: '26', url: 'wss://live.alsrori.com/'),
      pingEvery: Duration.zero,
    );

Map<String, dynamic> lastSent(_Transport t) =>
    Map<String, dynamic>.from(jsonDecode(t.sent.last) as Map);

void main() {
  test('the host tells the server the room exists with the site\'s own live:create', () async {
    final transport = _Transport();
    final announcer = LiveRoomAnnouncer(
        socket: socketOn(transport), timeout: const Duration(milliseconds: 300));
    final answer = announcer.announce(roomId: '610', title: 'ليلة', privacy: 'open');
    await Future<void>.delayed(Duration.zero);
    transport.push({'type': 'hello', 'uid': '26', 'sid': 's1'});
    await Future<void>.delayed(const Duration(milliseconds: 20));

    final sent = lastSent(transport);
    expect(sent['type'], 'live:create');
    expect(sent['roomId'], '610');
    expect(sent['title'], 'ليلة');
    expect(sent['privacy'], 'open');

    transport.push({'type': 'live:created', 'roomId': '610', 'hostUid': '26'});
    expect(await answer, isTrue);
    expect(announcer.created, isTrue);
    await announcer.close();
  });

  test('a create nobody answers is reported, never assumed', () async {
    final transport = _Transport();
    final announcer = LiveRoomAnnouncer(
        socket: socketOn(transport), timeout: const Duration(milliseconds: 120));
    expect(await announcer.announce(roomId: '610', title: 'ليلة'), isFalse);
    expect(announcer.created, isFalse);
    await announcer.close();
  });

  test('a server that never had the room is told again once', () async {
    final transport = _Transport();
    final announcer = LiveRoomAnnouncer(
        socket: socketOn(transport),
        timeout: const Duration(milliseconds: 400),
        retryAfter: const Duration(milliseconds: 30));
    final answer = announcer.announce(roomId: '610', title: 'ليلة');
    await Future<void>.delayed(Duration.zero);
    transport.push({'type': 'live:denied', 'room': '610', 'reason': 'ended'});
    await Future<void>.delayed(const Duration(milliseconds: 80));

    final creates = transport.sent.where((s) => s.contains('live:create')).length;
    expect(creates, 2, reason: 'the denial for a room it never had is answered by creating it again');

    transport.push({'type': 'live:created', 'roomId': '610', 'hostUid': '26'});
    expect(await answer, isTrue);
    await announcer.close();
  });

  test('a socket that comes back tells the server again', () async {
    final transport = _Transport();
    final announcer = LiveRoomAnnouncer(
        socket: socketOn(transport), timeout: const Duration(milliseconds: 300));
    final answer = announcer.announce(roomId: '610', title: 'ليلة');
    await Future<void>.delayed(Duration.zero);
    transport.push({'type': 'live:created', 'roomId': '610'});
    expect(await answer, isTrue);
    final before = transport.sent.where((s) => s.contains('live:create')).length;

    transport.push({'type': 'reconnected'});
    await Future<void>.delayed(const Duration(milliseconds: 20));
    final after = transport.sent.where((s) => s.contains('live:create')).length;
    expect(after, before + 1);
    expect(announcer.created, isFalse);
    await announcer.close();
  });

  test('ending the room sends live:end before the socket closes', () async {
    final transport = _Transport();
    final announcer = LiveRoomAnnouncer(
        socket: socketOn(transport), timeout: const Duration(milliseconds: 300));
    final answer = announcer.announce(roomId: '610', title: 'ليلة');
    await Future<void>.delayed(Duration.zero);
    transport.push({'type': 'live:created', 'roomId': '610'});
    await answer;
    await announcer.end();
    expect(lastSent(transport)['type'], 'live:end');
    expect(lastSent(transport)['roomId'], '610');
  });
}
