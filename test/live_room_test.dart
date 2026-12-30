import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/feed/live_room_screen.dart';
import 'package:alsrori_app/utilities/live_api.dart';

Map<String, dynamic> wrap(Object? data) => {
      'statusCode': 200,
      'body': {'status': 'success', 'data': data, 'timestamp': 1}
    };

Map<String, dynamic> roomData({bool ended = false, List<Map> comments = const []}) => {
      'room': {'post_id': '7', 'title': 'ليلة في القاهرة', 'host_name': 'Mahmoud', 'ended': ended ? 1 : 0},
      'viewers': 128,
      'likes': 90,
      'ended': ended,
      'comments': comments,
      'gifts': [],
      'gifts_catalog': [
        {'gift_id': '1', 'name': 'وردة', 'price': 5},
      ],
      'wallet': {'balance': '250'},
    };

void main() {
  tearDown(() {
    liveGet = (p, q) => throw StateError('no request expected');
    livePost = (p, b) => throw StateError('no request expected');
  });

  testWidgets('the room draws the host chip, the counter, the feed and its two tabs', (t) async {
    liveGet = (p, q) async => wrap(roomData(comments: [
          {'id': '1', 'name': 'Sara', 'text': 'أهلاً'}
        ]));
    await t.pumpWidget(const MaterialApp(home: LiveRoomScreen(postId: '7')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));

    /* the site's phone stage carries the host chip and the counters, not the room's title */
    expect(find.byKey(const ValueKey('live_host_chip')), findsOneWidget);
    /* twice on purpose: once in the top chip and once on the host's own tile, as the site has it */
    expect(find.text('Mahmoud'), findsNWidgets(2));
    expect(find.byKey(const ValueKey('live_viewers_chip')), findsOneWidget);
    expect(find.byKey(const ValueKey('live_timer_chip')), findsNothing);
    /* the room is the picture: no tab strip, the comments float over it, and the viewers and
       members live behind the people button in the input bar */
    expect(find.byKey(const ValueKey('live_input_bar')), findsOneWidget);
    expect(find.byKey(const ValueKey('live_bar_people')), findsOneWidget);
    expect(find.byKey(const ValueKey('live_tab_chat')), findsNothing);
    expect(find.byKey(const ValueKey('live_chat_list')), findsOneWidget);
    expect(find.textContaining('أهلاً'), findsOneWidget);
  });

  testWidgets('a room that loses the site says so instead of freezing', (t) async {
    var calls = 0;
    liveGet = (p, q) async {
      calls += 1;
      if (calls > 1) throw StateError('offline');
      return wrap(roomData());
    };
    await t.pumpWidget(const MaterialApp(home: LiveRoomScreen(postId: '7')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const ValueKey('live_offline_banner')), findsNothing,
        reason: 'the room is answering, so nothing is wrong yet');

    /* one failed poll is a hiccup; two in a row means the room on screen is no longer live */
    await t.pump(const Duration(seconds: 4));
    await t.pump();
    expect(find.byKey(const ValueKey('live_offline_banner')), findsNothing);
    await t.pump(const Duration(seconds: 4));
    await t.pump();
    expect(find.byKey(const ValueKey('live_offline_banner')), findsOneWidget);
    expect(find.byKey(const ValueKey('live_offline_retry')), findsOneWidget);
  });

  testWidgets('a comment is sent and shows in the chat at once', (t) async {
    liveGet = (p, q) async => wrap(roomData());
    livePost = (p, b) async {
      expect(p, 'live/comment');
      expect(b['text'], 'مرحبا');
      return wrap({'id': '99'});
    };
    await t.pumpWidget(const MaterialApp(home: LiveRoomScreen(postId: '7')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));

    await t.enterText(find.byKey(const ValueKey('live_comment_field')), 'مرحبا');
    await t.tap(find.byKey(const ValueKey('live_send')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('مرحبا', findRichText: true), findsOneWidget);
  });

  testWidgets('an ended room shows the ended overlay and hides the composer', (t) async {
    liveGet = (p, q) async => wrap(roomData(ended: true));
    await t.pumpWidget(const MaterialApp(home: LiveRoomScreen(postId: '7')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const ValueKey('live_ended')), findsOneWidget);
    expect(find.byKey(const ValueKey('live_comment_field')), findsNothing);
  });

  testWidgets('the frame takes the stream ratio, so a portrait camera stays portrait', (t) async {
    liveGet = (p, q) async => wrap(roomData());
    await t.pumpWidget(const MaterialApp(home: LiveRoomScreen(postId: '7', streamAspect: 9 / 16)));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    /* the picture fills the phone, so the ratio is the shape of the box inside the fit */
    final box = t.widget<SizedBox>(find.byKey(const ValueKey('live_stream_ratio')));
    expect(box.width! / box.height!, closeTo(9 / 16, 0.001));
  });

  testWidgets('with no ratio yet the frame falls back to portrait, never to a landscape slice', (t) async {
    liveGet = (p, q) async => wrap(roomData());
    await t.pumpWidget(const MaterialApp(home: LiveRoomScreen(postId: '7')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    final box = t.widget<SizedBox>(find.byKey(const ValueKey('live_stream_ratio')));
    expect(box.width! / box.height!, closeTo(9 / 16, 0.001));
  });

  testWidgets('the viewers tab asks the site and lists who is there', (t) async {
    t.view.physicalSize = const Size(800, 1600);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    liveGet = (p, q) async {
      if (p == 'live/viewers') {
        return wrap({
          'viewers': [
            {'name': 'Nour'},
            {'name': 'Ali'},
          ]
        });
      }
      return wrap(roomData());
    };
    await t.pumpWidget(const MaterialApp(home: LiveRoomScreen(postId: '7')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    await t.tap(find.byKey(const ValueKey('live_bar_people')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    final tiles = find.descendant(
        of: find.byKey(const ValueKey('live_viewers_list')), matching: find.byType(ListTile));
    expect(tiles, findsNWidgets(2));
    expect(find.textContaining('Nour', findRichText: true), findsOneWidget);
  });
}
