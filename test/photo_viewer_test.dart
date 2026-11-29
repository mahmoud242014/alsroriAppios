import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/screens/feed/feed_screen.dart';

final _png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==');

Map<String, dynamic> post() => {
      'post_id': '9',
      'post_type': 'photos',
      'privacy': 'public',
      'time': DateTime.now()
          .toUtc()
          .subtract(const Duration(hours: 1))
          .toString()
          .split('.')
          .first,
      'text_plain': 'caption of the photo post',
      'post_author_name': 'Bob',
      'post_author_picture': '',
      'reactions_total_count': 3,
      'comments': '5',
      'shares': '2',
      'i_react': false,
      'photos': [
        {'source': 'photos/a.jpg'},
        {'source': 'photos/b.jpg'}
      ],
    };

void main() {
  late List<String?> sent;
  setUp(() {
    sent = [];
    PostCard.reactRequest = (id, r) async {
      sent.add(r);
      return 200;
    };
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync().path,
    );
  });

  Future<void> open(WidgetTester t,
      {TextDirection dir = TextDirection.ltr, bool dark = true}) async {
    t.view.physicalSize = const Size(640, 1400);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
      child: MaterialApp(
        theme: dark ? ThemeData.dark() : ThemeData.light(),
        builder: (c, w) => Directionality(textDirection: dir, child: w!),
        home: Scaffold(
          body: ListView(children: [
            PostCard(
                post: post(),
                photoBuilder: (u) => const ColoredBox(color: Colors.blueGrey),
                galleryProvider: (u) => MemoryImage(_png)),
          ]),
        ),
      ),
    ));
    await t.pump();
    await t.tap(find.byKey(const Key('photo_tile_0')));
    await t.pump(const Duration(milliseconds: 500));
    await t.pump(const Duration(milliseconds: 500));
  }

  testWidgets(
      'tapping a photo opens the black viewer with author, caption and react/comment/share bar',
      (t) async {
    await open(t);
    expect(find.byKey(const Key('gallery_close')), findsOneWidget);
    expect(find.byKey(const Key('gallery_footer')), findsOneWidget);
    expect(
        find.descendant(
            of: find.byKey(const Key('gallery_footer')),
            matching: find.text('Bob')),
        findsOneWidget);
    expect(
        find.descendant(
            of: find.byKey(const Key('gallery_footer')),
            matching: find.text('caption of the photo post')),
        findsOneWidget);
    expect(
        find.descendant(
            of: find.byKey(const Key('gallery_footer')),
            matching: find.text('5')),
        findsOneWidget);
  });

  testWidgets(
      'reacting in the viewer sends the real reaction and updates the viewer and the card',
      (t) async {
    await open(t);
    expect(
        find.descendant(
            of: find.byKey(const Key('gallery_footer')),
            matching: find.text('3')),
        findsOneWidget);
    await t.tap(find.byKey(const Key('viewer_react_button')));
    await t.pump();
    await t.pump();
    expect(sent, ['like']);
    expect(
        find.descendant(
            of: find.byKey(const Key('gallery_footer')),
            matching: find.text('4')),
        findsOneWidget);
    await t.tap(find.byKey(const Key('gallery_close')));
    await t.pump(const Duration(milliseconds: 600));
    expect(find.text('Like'), findsOneWidget,
        reason: 'the card shows the same reaction');
    await t.pumpAndSettle(const Duration(seconds: 6));
  });

  testWidgets('hold react in the viewer: the strip opens above the bar',
      (t) async {
    await open(t);
    final g = await t.startGesture(
        t.getCenter(find.byKey(const Key('viewer_react_button'))));
    await t.pump(const Duration(milliseconds: 700));
    expect(find.byKey(const Key('reaction_strip')), findsOneWidget);
    await g.moveTo(t.getCenter(find.byKey(const Key('reaction_item_angry'))));
    await g.up();
    await t.pump();
    await t.pump();
    expect(sent, ['angry']);
    await t.pumpAndSettle(const Duration(seconds: 6));
  });

  for (final dark in [true, false]) {
    testWidgets('render viewer rtl 320 ${dark ? 'dark' : 'light'}', (t) async {
      await open(t, dir: TextDirection.rtl, dark: dark);
      await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile(
              'goldens/viewer_rtl_${dark ? 'dark' : 'light'}.png'));
      await t.tap(find.byKey(const Key('gallery_close')));
      await t.pumpAndSettle(const Duration(seconds: 6));
    });
  }
}
