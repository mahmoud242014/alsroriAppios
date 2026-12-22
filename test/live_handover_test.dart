import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/feed/live_room_screen.dart';
import 'package:alsrori_app/utilities/live_api.dart';
import 'package:alsrori_app/utilities/live_room.dart' as socket_room;
import 'package:alsrori_app/utilities/live_socket.dart';

/// Handing the broadcast over, taken from the site's own room script:
/// the host sends `live:handover` with the room id and the guest's uid, the server answers both
/// sides with `live:role` and a roster that carries the new host uid, and the old host stops
/// publishing without leaving the room.

Map<String, dynamic> wrap(Object? data) => {
      'statusCode': 200,
      'body': {'status': 'success', 'data': data}
    };

/// A socket that opens, records what this side sent, and lets a test push what the server says.
class _CapturingTransport implements LiveSocketTransport {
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

LiveSocket socketOn(_CapturingTransport transport) => LiveSocket(
      transportFactory: () => transport,
      tokenFetcher: ({String? room}) async =>
          const LiveToken(token: 'tok', uid: '501', url: 'wss://live.alsrori.com/'),
      pingEvery: Duration.zero,
    );

Map<String, dynamic> lastSent(_CapturingTransport transport) =>
    Map<String, dynamic>.from(jsonDecode(transport.sent.last) as Map);

void main() {
  test('the host hands the broadcast over with the site\'s own message', () async {
    final transport = _CapturingTransport();
    final room = socket_room.LiveRoom(socket: socketOn(transport));
    await room.join('77');
    transport.push({'type': 'hello', 'uid': '501', 'sid': 's1'});
    await pumpEventQueue();

    room.handover('502');

    final message = lastSent(transport);
    expect(message['type'], 'live:handover');
    expect(message['roomId'], '77');
    /* the server reads the uid as a number: a string uid is dropped as a bad op */
    expect(message['uid'], 502);
  });

  test('the roster naming a new host takes the role off the old one', () async {
    final transport = _CapturingTransport();
    final room = socket_room.LiveRoom(socket: socketOn(transport));
    await room.join('77');
    transport.push({'type': 'hello', 'uid': '501', 'sid': 's1'});
    transport.push({'type': 'live:created', 'roomId': '77', 'hostUid': '501'});
    await pumpEventQueue();
    expect(room.state.myRole, socket_room.LiveRole.host);
    expect(room.state.iAmHost, isTrue);

    /* the handover: the roster carries the guest as the new host. The role line for this side has
       not arrived yet, and the old host is still marked host in the list. */
    transport.push({
      'type': 'live:roster',
      'hostUid': '502',
      'count': 2,
      'viewers': [
        {'uid': '501', 'role': 'host'},
        {'uid': '502', 'role': 'guest'},
      ],
    });
    await pumpEventQueue();

    expect(room.state.hostUid, '502');
    expect(room.state.myRole, socket_room.LiveRole.viewer);
    expect(room.state.iAmHost, isFalse);
  });

  test('the guest who was handed the room reads as the host', () async {
    final transport = _CapturingTransport();
    final room = socket_room.LiveRoom(socket: socketOn(transport));
    await room.join('77');
    transport.push({'type': 'hello', 'uid': '501', 'sid': 's1'});
    transport.push({'type': 'live:joined', 'roomId': '77', 'hostUid': '502', 'viewers': ['501', '502']});
    await pumpEventQueue();
    expect(room.state.iAmHost, isFalse);

    transport.push({
      'type': 'live:roster',
      'hostUid': '501',
      'count': 2,
      'viewers': [
        {'uid': '501', 'role': 'host'},
        {'uid': '502', 'role': 'viewer'},
      ],
    });
    await pumpEventQueue();

    expect(room.state.iAmHost, isTrue);
    expect(room.state.myRole, socket_room.LiveRole.host);
  });

  testWidgets('the host\'s member sheet offers the hand-over and sends it', (t) async {
    liveGet = (path, query) async => wrap({
          'room': {'post_id': '7', 'title': 'بث', 'host_id': '501', 'host_name': 'أنا', 'ended': 0},
          'me_id': '501',
          'viewers': 2,
          'likes': 0,
          'members': [
            {'user_id': '502', 'name': 'ضيف على الشاشة', 'mode': 'guest'},
          ],
          'comments': [],
          'gifts_catalog': [],
          'wallet': {},
        });

    final transport = _CapturingTransport();
    liveSocketRoomFactory = () => socket_room.LiveRoom(socket: socketOn(transport));

    await t.pumpWidget(const MaterialApp(home: LiveRoomScreen(postId: '7')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));

    await t.tap(find.byKey(const ValueKey('live_bar_people')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    await t.tap(find.byKey(const ValueKey('live_tab_members')));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('live_member_row_502')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));

    expect(find.byKey(const ValueKey('live_handover_502')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('live_handover_502')));
    await t.pump();

    final sent = transport.sent.map((e) => Map<String, dynamic>.from(jsonDecode(e) as Map)).toList();
    final handover = sent.where((m) => m['type'] == 'live:handover').toList();
    expect(handover, hasLength(1));
    expect(handover.single['roomId'], '7');
    expect(handover.single['uid'], 502);

    liveGet = (path, query) async => throw UnimplementedError();
  });

  testWidgets('a viewer is never offered the hand-over', (t) async {
    liveGet = (path, query) async => wrap({
          'room': {'post_id': '7', 'title': 'بث', 'host_id': '900', 'host_name': 'المضيف', 'ended': 0},
          'me_id': '501',
          'viewers': 2,
          'likes': 0,
          'members': [
            {'user_id': '502', 'name': 'ضيف على الشاشة', 'mode': 'guest'},
          ],
          'comments': [],
          'gifts_catalog': [],
          'wallet': {},
        });

    final transport = _CapturingTransport();
    liveSocketRoomFactory = () => socket_room.LiveRoom(socket: socketOn(transport));

    await t.pumpWidget(const MaterialApp(home: LiveRoomScreen(postId: '7')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));

    await t.tap(find.byKey(const ValueKey('live_bar_people')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    await t.tap(find.byKey(const ValueKey('live_tab_members')));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('live_member_row_502')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));

    expect(find.byKey(const ValueKey('live_handover_502')), findsNothing);
    liveGet = (path, query) async => throw UnimplementedError();
  });

  testWidgets('the room says so when the broadcast changes hands', (t) async {
    var hostId = '501';
    liveGet = (path, query) async => wrap({
          'room': {'post_id': '7', 'title': 'بث', 'host_id': hostId, 'host_name': 'أنا', 'ended': 0},
          'me_id': '501',
          'viewers': 2,
          'likes': 0,
          'members': const [],
          'comments': [],
          'gifts_catalog': [],
          'wallet': {},
        });

    var demoted = 0;
    final transport = _CapturingTransport();
    liveSocketRoomFactory = () => socket_room.LiveRoom(socket: socketOn(transport));

    await t.pumpWidget(MaterialApp(
      home: LiveRoomScreen(postId: '7', poll: const Duration(milliseconds: 50), onDemoted: () => demoted++),
    ));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const ValueKey('live_host_note')), findsNothing);

    hostId = '502';
    await t.pump(const Duration(milliseconds: 120));
    await t.pump(const Duration(milliseconds: 60));

    expect(demoted, 1);
    expect(find.byKey(const ValueKey('live_host_note')), findsOneWidget);

    /* the note is not sticky: it goes away on its own */
    await t.pump(const Duration(seconds: 6));
    expect(find.byKey(const ValueKey('live_host_note')), findsNothing);

    liveGet = (path, query) async => throw UnimplementedError();
  });
}
