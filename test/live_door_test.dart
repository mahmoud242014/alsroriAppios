import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/feed/feed_screen.dart' show buildFeedAppBar;
import 'package:alsrori_app/screens/feed/live_tab.dart' show LiveHomeScreen, liveDoorShipped;
import 'package:alsrori_app/utilities/live_api.dart';

/// He went looking for live and found nothing, because the only way in was a tab inside Explore.
/// The door is now a button in the feed header, where a person actually looks.
void main() {
  late Future<Map<String, dynamic>> Function(String, Map<String, String>) original;

  setUp(() {
    original = liveGet;
    /* the room list asks the site; an empty answer is the empty state, not an error */
    /* the list's own shape: rails, categories, total. A payload without them is a failure the
       screen shows with a retry, not an empty list */
    liveGet = (path, query) async => {
          'statusCode': 200,
          'body': {
            'status': 'success',
            'data': <String, dynamic>{
              'live_now': <dynamic>[],
              'top': <dynamic>[],
              'following': <dynamic>[],
              'categories': <dynamic>[],
              'total': 0,
            },
          },
        };
  });
  tearDown(() {
    liveGet = original;
    liveDoorShipped = false;
  });

  Widget host(Widget child) => MaterialApp(home: Scaffold(appBar: PreferredSize(
        preferredSize: const Size.fromHeight(kToolbarHeight),
        child: Builder(builder: (context) => child),
      )));

  testWidgets('the feed header carries the live door when the build ships it', (tester) async {
    liveDoorShipped = true;
    addTearDown(() => liveDoorShipped = false);
    await tester.pumpWidget(host(Builder(
      builder: (context) => buildFeedAppBar(context, null),
    )));
    await tester.pump();
    expect(find.byKey(const Key('header_live')), findsOneWidget,
        reason: 'live has to be findable without being told where');
  });

  testWidgets('the live screen is the room list with a go-live button', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: LiveHomeScreen()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('live_home_appbar')), findsOneWidget);
    expect(find.byKey(const ValueKey('live_go_live')), findsOneWidget,
        reason: 'hosting is part of the door, not a separate trip');
  });

  testWidgets('the door is absent in a build that does not ship it', (tester) async {
    liveDoorShipped = false; /* the default until a build has proven a publish */
    await tester.pumpWidget(host(Builder(
      builder: (context) => buildFeedAppBar(context, null),
    )));
    await tester.pump();
    expect(find.byKey(const Key('header_live')), findsNothing,
        reason: 'a button that ends in a failed camera is worse than no button');
  });
}
