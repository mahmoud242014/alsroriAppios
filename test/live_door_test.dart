import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/feed/live_watch_screen.dart';
import 'package:alsrori_app/utilities/live_api.dart';
import 'package:alsrori_app/utilities/live_engine.dart';

Map<String, dynamic> wrap(Object? data) => {
      'statusCode': 200,
      'body': {'status': 'success', 'data': data, 'timestamp': 1}
    };

Map<String, dynamic> room({String privacy = 'closed', String access = 'open'}) => {
      'room': {'post_id': '7', 'title': 'ليلة', 'host_name': 'Mahmoud', 'privacy': privacy},
      'privacy': privacy,
      'access': access,
      'viewers': 1,
      'likes': 0,
      'ended': false,
      'comments': [],
      'gifts': [],
      'gifts_catalog': [],
      'wallet': {'balance': '0'},
    };

/// A closed room's door: three different things to the person standing at it, so three states.
void main() {
  late FakeLiveEngine engine;
  late List<String> posts;

  setUp(() {
    engine = FakeLiveEngine();
    posts = [];
    createLiveEngine = () async => engine;
    liveGet = (path, query) async => wrap(room(access: 'open'));
    livePost = (path, body) async {
      posts.add(path);
      if (path == 'live/join') {
        return wrap({
          'post_id': '7',
          'channel': 'room-7',
          'uid': '5',
          'token': 't',
          'app_id': 'a',
        });
      }
      if (path == 'live/request_access') return wrap({'state': 'pending'});
      return wrap({'ok': true});
    };
  });

  tearDown(() {
    createLiveEngine = () async => AgoraLiveEngine();
    liveGet = (p, q) => throw StateError('no request expected');
    livePost = (p, b) => throw StateError('no request expected');
  });

  testWidgets('a closed room says it is closed and offers to ask, without joining', (t) async {
    liveGet = (path, query) async => wrap(room(access: 'open'));
    await t.pumpWidget(const MaterialApp(home: LiveWatchScreen(postId: '7')));
    await t.pumpAndSettle();

    expect(find.byKey(const ValueKey('live_door_title')), findsOneWidget);
    expect(find.text('This room is closed'), findsOneWidget);
    expect(engine.joined, isFalse, reason: 'a closed room hands out no stream');
    expect(find.byKey(const ValueKey('live_ask_to_enter')), findsOneWidget);
  });

  testWidgets('asking puts the person in the waiting state, not in the room', (t) async {
    liveGet = (path, query) async => wrap(room(access: 'open'));
    await t.pumpWidget(const MaterialApp(home: LiveWatchScreen(postId: '7')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('live_ask_to_enter')));
    await t.pumpAndSettle();

    expect(posts, contains('live/request_access'));
    expect(find.text('Your request is waiting for approval'), findsOneWidget);
    expect(engine.joined, isFalse);
  });

  testWidgets('a refusal is its own state, with the host\'s answer said plainly', (t) async {
    liveGet = (path, query) async => wrap(room(access: 'refused'));
    await t.pumpWidget(const MaterialApp(home: LiveWatchScreen(postId: '7')));
    await t.pumpAndSettle();
    expect(find.text('The host refused your request'), findsOneWidget);
    expect(find.byKey(const ValueKey('live_ask_to_enter')), findsNothing,
        reason: 'asking again is not offered after a refusal');
    expect(engine.joined, isFalse);
  });

  testWidgets('an open room joins as before', (t) async {
    liveGet = (path, query) async => wrap(room(privacy: 'open'));
    await t.pumpWidget(const MaterialApp(home: LiveWatchScreen(postId: '7')));
    await t.pumpAndSettle();
    expect(engine.joined, isTrue);
    expect(find.byKey(const ValueKey('live_door_title')), findsNothing);
  });
}
