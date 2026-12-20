import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/feed/live_watch_screen.dart';
import 'package:alsrori_app/utilities/live_api.dart';
import 'package:alsrori_app/utilities/live_engine.dart';

Map<String, dynamic> wrap(Object? data) => {
      'statusCode': 200,
      'body': {'status': 'success', 'data': data, 'timestamp': 1}
    };

Map<String, dynamic> roomData() => {
      'room': {'post_id': '7', 'title': 'ليلة', 'host_name': 'Mahmoud', 'cover': ''},
      'viewers': 12,
      'likes': 3,
      'ended': false,
      'comments': [],
      'gifts': [],
      'gifts_catalog': [],
      'wallet': {'balance': '0'},
    };

/// Watching a live: the app asks the site for its own room and token, joins the channel as a
/// viewer, and the room draws the host's picture once it arrives.
void main() {
  late FakeLiveEngine engine;

  setUp(() {
    engine = FakeLiveEngine();
    createLiveEngine = () async => engine;
    liveGet = (path, query) async => wrap(roomData());
    livePost = (path, body) async {
      if (path == 'live/join') {
        return wrap({
          'post_id': '7',
          'channel': 'room-7',
          'uid': '555',
          'token': 'tok',
          'app_id': 'app',
          'title': 'ليلة',
        });
      }
      return wrap({'ok': true});
    };
  });

  tearDown(() {
    createLiveEngine = () async => AgoraLiveEngine();
    liveGet = (p, q) => throw StateError('no request expected');
    livePost = (p, b) => throw StateError('no request expected');
  });

  testWidgets('the app joins the room as a viewer and shows the host picture', (t) async {
    await t.pumpWidget(const MaterialApp(home: LiveWatchScreen(postId: '7')));
    // The open room polls; advance one frame instead of waiting for all work to stop.
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));

    expect(engine.joined, isTrue);
    expect(engine.host, isFalse, reason: 'a viewer never publishes');
    expect(engine.channel, 'room-7');
    expect(engine.calls, contains('join:viewer:room-7'));

    /* before anybody publishes the room shows the room itself, not a black hole */
    expect(find.byKey(const ValueKey('live_stream_frame')), findsOneWidget);
    expect(find.byKey(const Key('fake-live-remote')), findsNothing);

    engine.arrive(aspect: 0.5625);
    // The open room polls; advance one frame instead of waiting for all work to stop.
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const Key('fake-live-remote')), findsOneWidget);
  });

  testWidgets('leaving the screen leaves the channel and tells the site', (t) async {
    await t.pumpWidget(const MaterialApp(home: LiveWatchScreen(postId: '7')));
    // The open room polls; advance one frame instead of waiting for all work to stop.
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    await t.pumpWidget(const SizedBox());
    await t.pump();
    expect(engine.calls, contains('leave'));
    expect(engine.calls, contains('dispose'));
  });

  testWidgets('a room the site will not hand over says so instead of joining', (t) async {
    livePost = (path, body) async => wrap({'post_id': '7', 'channel': '', 'token': '', 'app_id': ''});
    await t.pumpWidget(const MaterialApp(home: LiveWatchScreen(postId: '7')));
    // The open room polls; advance one frame instead of waiting for all work to stop.
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const ValueKey('live_watch_error')), findsOneWidget);
    expect(engine.joined, isFalse);
  });
}
