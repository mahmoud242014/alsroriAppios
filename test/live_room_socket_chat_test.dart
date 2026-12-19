import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/feed/live_room_screen.dart';
import 'package:alsrori_app/utilities/live_api.dart';
import 'package:alsrori_app/utilities/live_room.dart' as socket_room;
import 'package:alsrori_app/utilities/live_socket.dart';

/// Chat arrives over the site's socket, not on the next poll.
Map<String, dynamic> wrap(Object? data) => {
      'statusCode': 200,
      'body': {'status': 'success', 'data': data}
    };

/// A socket that never opens and never answers: the screen must still draw the room from the poll.
class _SilentTransport implements LiveSocketTransport {
  final _out = StreamController<Map<String, dynamic>>.broadcast();
  @override
  Stream<Map<String, dynamic>> get messages => _out.stream;
  @override
  Future<void> connect(Uri url) async {}
  @override
  void send(String text) {}
  @override
  void setPingInterval(Duration? every) {}
  @override
  Future<void> close() async {}
}

class _FakeRoom extends socket_room.LiveRoom {
  _FakeRoom() : super(socket: LiveSocket(transportFactory: _SilentTransport.new));

  final _mine = StreamController<socket_room.LiveRoomState>.broadcast();

  @override
  Stream<socket_room.LiveRoomState> get states => _mine.stream;

  void push(socket_room.LiveChatLine line) {
    _mine.add(socket_room.LiveRoomState(chat: [line]));
  }

  @override
  Future<void> join(String roomId) async {}

  @override
  void leave() {}

  @override
  Future<void> dispose() async {}
}

void main() {
  tearDown(() {
    liveSocketRoomFactory = null;
  });

  testWidgets('a comment said on the socket lands without waiting for a poll', (t) async {
    liveGet = (p, q) async => wrap({
          'room': {'post_id': '7', 'title': 'بث', 'host_name': 'محمود', 'ended': 0},
          'viewers': 3,
          'likes': 0,
          'comments': [],
          'gifts_catalog': [],
          'wallet': {},
        });

    final room = _FakeRoom();
    liveSocketRoomFactory = () => room;

    await t.pumpWidget(const MaterialApp(home: LiveRoomScreen(postId: '7')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));

    room.push(const socket_room.LiveChatLine(uid: '502', text: 'وصلت من السوكيت', mid: 'm-1'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));

    expect(find.textContaining('وصلت من السوكيت', findRichText: true), findsOneWidget);
  });
}
