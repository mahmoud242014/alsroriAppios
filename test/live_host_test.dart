import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/feed/live_host_screen.dart';
import 'package:alsrori_app/utilities/live_api.dart';

Map<String, dynamic> wrap(Object? data) => {
      'statusCode': 200,
      'body': {'status': 'success', 'data': data, 'timestamp': 1}
    };

void main() {
  tearDown(() {
    liveGet = (p, q) => throw StateError('no request expected');
    livePost = (p, b) => throw StateError('no request expected');
  });

  Future<void> pumpHost(WidgetTester t, {Future<String?> Function()? capture}) async {
    t.view.physicalSize = const Size(800, 1600);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    liveGet = (p, q) async => wrap({
          'live_now': [],
          'top': [],
          'following': [],
          'categories': [
            {'category_id': '3', 'name': 'ألعاب'}
          ],
          'total': 0,
        });
    await t.pumpWidget(MaterialApp(home: LiveHostScreen(coverCapture: capture)));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
  }

  testWidgets('the preview is shaped to the camera, not to a fixed box', (t) async {
    await pumpHost(t);
    final fallback = t.widget<AspectRatio>(find.byKey(const ValueKey('live_host_frame')));
    expect(fallback.aspectRatio, closeTo(3 / 4, 0.001));
  });

  testWidgets('a live cannot start without a title, and says so', (t) async {
    await pumpHost(t);
    await t.tap(find.byKey(const ValueKey('live_go')));
    await t.pump();
    expect(find.text('Give the live a title first.'), findsOneWidget);
  });

  testWidgets('going live sends the title, the category, the tips flag and the cover', (t) async {
    Map<String, dynamic>? sent;
    livePost = (p, b) async {
      expect(p, 'live/start');
      sent = b;
      return wrap({'post_id': '42', 'channel': 'ch', 'uid': '7', 'token': 't', 'app_id': 'a', 'title': 'ليلة'});
    };
    await pumpHost(t, capture: () async => 'AQIDBA==');
    await t.enterText(find.byKey(const ValueKey('live_title')), 'ليلة');
    await t.tap(find.byKey(const ValueKey('live_tips')));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('live_go')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));

    expect(sent, isNotNull);
    expect(sent!['title'], 'ليلة');
    expect(sent!['category_id'], '3');
    expect(sent!['tips'], '1');
    expect(sent!['cover'], 'AQIDBA==');
    // the live controls replace the form
    expect(find.byKey(const ValueKey('live_host_timer')), findsOneWidget);
    expect(find.byKey(const ValueKey('live_end')), findsOneWidget);
    expect(find.byKey(const ValueKey('live_title')), findsNothing);
  });

  testWidgets('ending the live tells the site and returns to the form', (t) async {
    final posted = <String>[];
    livePost = (p, b) async {
      posted.add(p);
      if (p == 'live/start') {
        return wrap({'post_id': '42', 'channel': 'ch', 'uid': '7', 'token': 't', 'app_id': 'a', 'title': 'x'});
      }
      return wrap({});
    };
    await pumpHost(t);
    await t.enterText(find.byKey(const ValueKey('live_title')), 'ليلة');
    await t.tap(find.byKey(const ValueKey('live_go')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    await t.tap(find.byKey(const ValueKey('live_end')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(posted, contains('live/end'));
    expect(find.byKey(const ValueKey('live_title')), findsOneWidget);
  });
}
