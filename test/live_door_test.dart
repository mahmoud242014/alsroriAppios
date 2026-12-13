import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/feed/feed_screen.dart' show buildFeedAppBar;
import 'package:alsrori_app/screens/feed/live_tab.dart' show LiveHomeScreen;
import 'package:alsrori_app/utilities/live_api.dart';

/// He went looking for live and found nothing, because the only way in was a tab inside Explore.
/// The door is now a button in the feed header, where a person actually looks.
void main() {
  late Future<Map<String, dynamic>> Function(String, Map<String, String>) original;

  setUp(() {
    original = liveGet;
    /* the room list asks the site; an empty answer is the empty state, not an error */
    liveGet = (path, query) async => {
          'statusCode': 200,
          'body': {'status': 'success', 'data': <String, dynamic>{'rooms': <dynamic>[], 'categories': <dynamic>[]}},
        };
  });
  tearDown(() => liveGet = original);

  Widget host(Widget child) => MaterialApp(home: Scaffold(appBar: PreferredSize(
        preferredSize: const Size.fromHeight(kToolbarHeight),
        child: Builder(builder: (context) => child),
      )));

  testWidgets('the feed header carries the live door', (tester) async {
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
}
