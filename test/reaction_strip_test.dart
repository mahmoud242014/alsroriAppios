import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/screens/feed/feed_screen.dart';

Map<String, dynamic> post(
        {Map? reactions, bool mine = false, String? mineType}) =>
    {
      'post_id': '9',
      'post_type': 'text',
      'privacy': 'public',
      'time': DateTime.now()
          .toUtc()
          .subtract(const Duration(hours: 1))
          .toString()
          .split('.')
          .first,
      'text_plain': 'hi',
      'post_author_name': 'Bob',
      'post_author_picture': '',
      'reactions_total_count': 0,
      'comments': '0',
      'shares': '0',
      if (reactions != null) 'reactions': reactions,
      'i_react': mine,
      'i_reaction': mineType,
    };

void main() {
  PostCard.reactRequest = (id, r) async => 200;
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync().path,
    );
  });

  Future<void> pump(WidgetTester t, Map<String, dynamic> p,
      {TextDirection dir = TextDirection.ltr}) async {
    t.view.physicalSize = const Size(640, 1400);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
      child: MaterialApp(
        builder: (c, w) => Directionality(textDirection: dir, child: w!),
        home: Scaffold(
            body: ListView(children: [PostCard(key: UniqueKey(), post: p)])),
      ),
    ));
    await t.pump();
  }

  Future<TestGesture> hold(WidgetTester t) async {
    final g = await t
        .startGesture(t.getCenter(find.byKey(const Key('post_react_button'))));
    await t.pump(const Duration(milliseconds: 700));
    return g;
  }

  testWidgets(
      'not reacted: the button says React; holding it opens the floating strip with all seven reactions',
      (t) async {
    await pump(t, post());
    expect(find.text('React'), findsOneWidget);
    final g = await hold(t);
    expect(find.byKey(const Key('reaction_strip')), findsOneWidget);
    for (final r in ['like', 'love', 'haha', 'wow', 'sad', 'angry', 'yay']) {
      expect(find.byKey(Key('reaction_item_$r')), findsOneWidget);
    }
    /* the strip floats above the action row */
    expect(
        t.getBottomLeft(find.byKey(const Key('reaction_strip'))).dy,
        lessThan(
            t.getTopLeft(find.byKey(const Key('post_react_button'))).dy + 4));
    await g.up();
    await t.pump();
  });

  testWidgets(
      'slide over Love and release: it grows while hovered, then the button shows Love',
      (t) async {
    await pump(t, post());
    final g = await hold(t);
    double scale(String r) => t
        .widget<AnimatedScale>(find.descendant(
            of: find.byKey(Key('reaction_item_$r')),
            matching: find.byType(AnimatedScale)))
        .scale;
    expect(scale('love'), 1.0);
    await g.moveTo(t.getCenter(find.byKey(const Key('reaction_item_love'))));
    await t.pump(const Duration(milliseconds: 200));
    expect(scale('love'), 1.35);
    expect(scale('like'), 1.0);
    await g.up();
    await t.pump();
    expect(find.byKey(const Key('reaction_strip')), findsNothing);
    expect(find.text('Love'), findsOneWidget,
        reason: 'the chosen type shows on the button at once');
    await t.pumpAndSettle(const Duration(seconds: 6));
  });

  testWidgets(
      'lift without choosing: strip stays, tapping Angry picks it; tapping away closes it',
      (t) async {
    await pump(t, post());
    var g = await hold(t);
    await g.up();
    await t.pump();
    expect(find.byKey(const Key('reaction_strip')), findsOneWidget);
    await t.tap(find.byKey(const Key('reaction_item_angry')));
    await t.pump();
    expect(find.byKey(const Key('reaction_strip')), findsNothing);
    expect(find.text('Angry'), findsOneWidget);
    await t.pumpAndSettle(const Duration(seconds: 6));
    await pump(t, post());
    g = await hold(t);
    await g.up();
    await t.pump();
    await t.tapAt(const Offset(40, 650));
    await t.pump();
    expect(find.byKey(const Key('reaction_strip')), findsNothing);
    expect(find.text('React'), findsOneWidget, reason: 'nothing chosen');
  });

  testWidgets(
      'already reacted with Angry: the button says Angry and the strip marks it',
      (t) async {
    await pump(
        t, post(mine: true, mineType: 'angry', reactions: {'angry': '3'}));
    expect(find.text('Angry'), findsOneWidget);
    expect(find.byKey(const Key('post_reaction_badge_angry')), findsOneWidget);
    expect(find.byKey(const Key('post_reaction_badge_like')), findsNothing);
  });

  testWidgets(
      'right to left: the strip keeps the same order as in English',
      (t) async {
    await pump(t, post(), dir: TextDirection.rtl);
    final g = await hold(t);
    /* the client asked for one order in both languages: like stays at the left end in Arabic too */
    expect(
        t.getCenter(find.byKey(const Key('reaction_item_like'))).dx,
        lessThan(t.getCenter(find.byKey(const Key('reaction_item_yay'))).dx));
    await g.moveTo(t.getCenter(find.byKey(const Key('reaction_item_love'))));
    await t.pump(const Duration(milliseconds: 200));
    double sc(String r) => t
        .widget<AnimatedScale>(find.descendant(
            of: find.byKey(Key('reaction_item_$r')),
            matching: find.byType(AnimatedScale)))
        .scale;
    expect(sc('love'), 1.35, reason: 'hover maps to the right icon in RTL');
    expect(sc('like'), 1.0);
    await g.up();
    await t.pump();
  });
}
