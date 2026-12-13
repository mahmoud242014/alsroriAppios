import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/feed/live_tab.dart' show LiveHomeScreen;
import 'package:alsrori_app/screens/feed/live_watch_screen.dart';
import 'package:alsrori_app/utilities/live_api.dart';

/// The site answers HTTP 200 and puts its verdict in the body's own status, with a message for the
/// person when it refuses. Reading statusCode alone made two different answers look the same: a
/// refused list became "Nobody is live right now" over a room that was live, and a refused join
/// became one generic sentence with the site's reason lost. These tests are that rule.
void main() {
  late Future<Map<String, dynamic>> Function(String, Map<String, String>) originalGet;
  late Future<Map<String, dynamic>> Function(String, Map<String, dynamic>) originalPost;

  setUp(() {
    originalGet = liveGet;
    originalPost = livePost;
  });
  tearDown(() {
    liveGet = originalGet;
    livePost = originalPost;
  });

  Map<String, dynamic> ok(Map<String, dynamic> data) => {
        'statusCode': 200,
        'body': {'status': 'success', 'data': data},
      };
  Map<String, dynamic> refused(String message) => {
        'statusCode': 200,
        'body': {'status': 'error', 'message': message},
      };

  testWidgets('a refused list shows the site words, never the empty state', (tester) async {
    liveGet = (path, query) async => refused('سجّل الدخول من جديد');
    await tester.pumpWidget(const MaterialApp(home: LiveHomeScreen()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('سجّل الدخول من جديد'), findsOneWidget,
        reason: 'the site said why; the screen shows why');
    expect(find.byKey(const ValueKey('live_empty')), findsNothing,
        reason: 'a refusal is not an empty list');
  });

  testWidgets('an empty answer that the site calls a success is the empty state', (tester) async {
    liveGet = (path, query) async => ok(<String, dynamic>{
          'live_now': <dynamic>[],
          'top': <dynamic>[],
          'following': <dynamic>[],
          'categories': <dynamic>[],
          'total': 0,
        });
    await tester.pumpWidget(const MaterialApp(home: LiveHomeScreen()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('live_empty')), findsOneWidget);
  });

  testWidgets('a refused join shows the site reason and retries from the top', (tester) async {
    var joins = 0;
    liveGet = (path, query) async {
      if (path == 'live/room') {
        return ok(<String, dynamic>{
          'room': <String, dynamic>{'post_id': '281', 'title': 'بث', 'privacy': 'open', 'ended': false},
          'privacy': 'open',
          'access': 'open',
          'viewers': 3,
          'likes': 0,
        });
      }
      return ok(<String, dynamic>{});
    };
    livePost = (path, body) async {
      if (path == 'live/join') {
        joins++;
        return refused('البث انتهى');
      }
      return ok(<String, dynamic>{});
    };
    await tester.pumpWidget(const MaterialApp(home: LiveWatchScreen(postId: '281')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('البث انتهى'), findsOneWidget, reason: 'the site reason, not a generic sentence');
    expect(find.byKey(const ValueKey('live_watch_retry')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('live_watch_retry')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(joins, 2, reason: 'retry asks the site again instead of leaving the room dead');
  });

  testWidgets('a page where a live list was promised is a failure, not an empty list', (tester) async {
    /* a wrong method matches no route, and the not-found path answers with a page: no rooms key,
       nothing to read. That is not "nobody is live". */
    liveGet = (path, query) async => ok(<String, dynamic>{'html': '<html>Not found</html>'});
    await tester.pumpWidget(const MaterialApp(home: LiveHomeScreen()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('live_empty')), findsNothing,
        reason: 'a shape the app does not know is not an empty room list');
    expect(find.byKey(const ValueKey('live_retry')), findsOneWidget);
  });

  testWidgets('a refusal that arrives as HTTP 500 still shows the site sentence', (tester) async {
    /* the route answered 500 for a business refusal until tonight, and may again if it is rolled
       back: the code is not the verdict, the body is */
    liveGet = (path, query) async => {
          'statusCode': 500,
          'body': {'status': 'error', 'message': 'الغرفة مقفولة'},
        };
    await tester.pumpWidget(const MaterialApp(home: LiveHomeScreen()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('الغرفة مقفولة'), findsOneWidget);
  });

  testWidgets('a refusal that arrives as HTTP 400 still shows the site sentence', (tester) async {
    liveGet = (path, query) async => {
          'statusCode': 400,
          'body': {'status': 'error', 'message': 'البث ده مش موجود'},
        };
    await tester.pumpWidget(const MaterialApp(home: LiveHomeScreen()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('البث ده مش موجود'), findsOneWidget);
  });

  testWidgets('a refused join on HTTP 500 shows the site sentence, not a generic line', (tester) async {
    liveGet = (path, query) async {
      if (path == 'live/room') {
        return ok(<String, dynamic>{
          'room': <String, dynamic>{'post_id': '191', 'title': 'بث', 'privacy': 'closed', 'ended': false},
          'privacy': 'closed',
          'access': 'accepted',
          'viewers': 1,
          'likes': 0,
        });
      }
      return ok(<String, dynamic>{});
    };
    livePost = (path, body) async {
      if (path == 'live/join') {
        return {
          'statusCode': 500,
          'body': {'status': 'error', 'message': 'الغرفة مقفولة'},
        };
      }
      return ok(<String, dynamic>{});
    };
    await tester.pumpWidget(const MaterialApp(home: LiveWatchScreen(postId: '191')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('الغرفة مقفولة'), findsOneWidget);
    expect(find.text('Could not join this live.'), findsNothing,
        reason: 'the site said why; the screen says why');
  });

  test('a 200 with a refusal status is a refusal, and a success keeps its data', () async {
    liveGet = (path, query) async => refused('ممنوع');
    await expectLater(LiveApi.sections(), throwsA(isA<LiveRefused>()));
    liveGet = (path, query) async => ok(<String, dynamic>{'total': 2});
    expect((await LiveApi.sections()).total, 2);
  });
}
