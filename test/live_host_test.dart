import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/feed/live_host_screen.dart';
import 'package:alsrori_app/utilities/live_api.dart';

Map<String, dynamic> wrap(Object? data) => {
      'statusCode': 200,
      'body': {'status': 'success', 'data': data, 'timestamp': 1}
    };

/// The host screen asks two routes: the category list for the form, and the room itself once the
/// live body is up. The room is the screen the host sits in now, so its read has to answer too.
Map<String, dynamic> hostGet(String path) => path == 'live/room'
    ? wrap({
        'room': {'post_id': '42', 'title': 'ليلة', 'host_id': '7', 'host_name': 'أنا', 'ended': 0},
        'me_id': '7',
        'viewers': 0,
        'likes': 0,
        'members': [],
        'comments': [],
        'gifts_catalog': [],
        'wallet': {},
      })
    : wrap({
        'live_now': [],
        'top': [],
        'following': [],
        'categories': [
          {'category_id': '3', 'name': 'ألعاب'}
        ],
        'total': 0,
      });

void main() {
  tearDown(() {
    liveGet = (p, q) => throw StateError('no request expected');
    livePost = (p, b) => throw StateError('no request expected');
  });

  Future<void> pumpHost(WidgetTester t, {Future<String?> Function()? capture}) async {
    t.view.physicalSize = const Size(800, 1600);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    liveGet = (p, q) async => hostGet(p);
    await t.pumpWidget(MaterialApp(home: LiveHostScreen(coverCapture: capture)));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
  }

  testWidgets('a refused camera says what to open and where, not a black studio', (t) async {
    addTearDown(() => livePermissionProbe = null);
    livePermissionProbe = () async => const LivePermissionGap(camera: true, microphone: true, permanent: true);
    await pumpHost(t);
    await t.enterText(find.byKey(const ValueKey('live_title')), 'ليلة');
    await t.tap(find.byKey(const ValueKey('live_go')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));

    expect(find.byKey(const ValueKey('live_permission_block')), findsOneWidget);
    expect(find.byKey(const ValueKey('live_open_settings')), findsOneWidget);
    expect(find.byKey(const ValueKey('live_permission_retry')), findsOneWidget);
    /* the harness has no EasyLocalization, so the key is the English sentence */
    expect(find.text('The broadcast needs the camera and the microphone'), findsOneWidget);
  });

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
    expect(find.byKey(const ValueKey('live_bar_end')), findsOneWidget);
    expect(find.byKey(const ValueKey('live_title')), findsNothing);
  });

  testWidgets('the screen says you are live only once the channel is publishing', (t) async {
    /* the room exists on the site the moment start answers; the camera is not up yet. Saying
       "you are live" then is what put a running timer over a black frame. */
    final gate = Completer<bool>();
    var asked = 0;
    livePost = (p, b) async {
      if (p == 'live/start') {
        return wrap({'post_id': '42', 'channel': 'ch', 'uid': '7', 'token': 't', 'app_id': 'a', 'title': 'x'});
      }
      return wrap({});
    };
    t.view.physicalSize = const Size(800, 1600);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    liveGet = (p, q) async => hostGet(p);
    await t.pumpWidget(MaterialApp(
      home: LiveHostScreen(onStarted: (c, privacy) {
        asked++;
        return gate.future;
      }),
    ));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    await t.enterText(find.byKey(const ValueKey('live_title')), 'ليلة');
    await t.tap(find.byKey(const ValueKey('live_go')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));

    expect(asked, 1);
    expect(find.text('You are live'), findsNothing,
        reason: 'the site said yes and the camera has not; that is not being on air');
    expect(find.byKey(const ValueKey('live_bar_end')), findsNothing);
    expect(find.byKey(const ValueKey('live_title')), findsOneWidget,
        reason: 'the form stays, and with it the phone camera the channel is about to take');

    gate.complete(true);
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('You are live'), findsOneWidget);
    expect(find.byKey(const ValueKey('live_bar_end')), findsOneWidget);
  });

  testWidgets('a camera that never publishes is one state with a retry, not two screens', (t) async {
    var publishing = false;
    livePost = (p, b) async {
      if (p == 'live/start') {
        return wrap({'post_id': '42', 'channel': 'ch', 'uid': '7', 'token': 't', 'app_id': 'a', 'title': 'x'});
      }
      return wrap({});
    };
    t.view.physicalSize = const Size(800, 1600);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    liveGet = (p, q) async => hostGet(p);
    await t.pumpWidget(MaterialApp(
      home: LiveHostScreen(onStarted: (c, privacy) async => publishing),
    ));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    await t.enterText(find.byKey(const ValueKey('live_title')), 'ليلة');
    await t.tap(find.byKey(const ValueKey('live_go')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));

    expect(find.text('You are live'), findsNothing);
    expect(find.byKey(const ValueKey('live_host_error')), findsOneWidget);
    expect(find.byKey(const ValueKey('live_publish_retry')), findsOneWidget);
    expect(find.byKey(const ValueKey('live_publish_end')), findsOneWidget);

    publishing = true;
    await t.tap(find.byKey(const ValueKey('live_publish_retry')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('You are live'), findsOneWidget,
        reason: 'the retry re-joins the room that already exists');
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
    await t.tap(find.byKey(const ValueKey('live_bar_end')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(posted, contains('live/end'));
    expect(find.byKey(const ValueKey('live_title')), findsOneWidget);
  });
}
