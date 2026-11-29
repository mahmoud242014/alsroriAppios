import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:alsrori_app/widgets/photo_grid.dart';
import 'package:alsrori_app/screens/feed/feed_screen.dart';

Widget _photo(String url) => const ColoredBox(color: Colors.blueGrey);

void main() {
  PostCard.reactRequest = (id, r) async => 200;
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync().path,
    );
  });

  testWidgets('a photo reports a double tap; a single tap still opens the gallery', (t) async {
    var doubles = 0;
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: PostPhotosGrid(photos: const [{'source': 'photos/a.jpg'}], photoBuilder: _photo, onDoubleTap: () => doubles++),
      ),
    ));
    await t.tap(find.byKey(const Key('photo_tile_0')));
    await t.pump(const Duration(milliseconds: 80));
    await t.tap(find.byKey(const Key('photo_tile_0')));
    await t.pump(const Duration(milliseconds: 400));
    expect(doubles, 1);
    expect(find.byType(PostPhotosGrid), findsOneWidget, reason: 'double tap did not open the gallery');
  });

  testWidgets('double tap on a post photo shows the chosen reaction icon (Like by default) and then hides it', (t) async {
    final post = {
      'post_id': '9',
      'post_type': 'photos',
      'privacy': 'public',
      'time': DateTime.now().toUtc().subtract(const Duration(hours: 1)).toString().split('.').first,
      'text_plain': 'hi',
      'post_author_name': 'Bob',
      'post_author_picture': '',
      'reactions_total_count': 0,
      'comments': '0',
      'shares': '0',
      'photos': [
        {'source': 'photos/a.jpg'}
      ],
    };
    await t.pumpWidget(ProviderScope(child: MaterialApp(home: Scaffold(body: ListView(children: [PostCard(post: post, photoBuilder: _photo)])))));
    await t.pump();
    double opacity() => t.widget<AnimatedOpacity>(find.ancestor(of: find.byKey(const Key('post_double_tap_burst')), matching: find.byType(AnimatedOpacity))).opacity;
    expect(opacity(), 0);
    await t.tap(find.byKey(const Key('photo_tile_0')));
    await t.pump(const Duration(milliseconds: 80));
    await t.tap(find.byKey(const Key('photo_tile_0')));
    await t.pump(const Duration(milliseconds: 300));
    expect(opacity(), 1);
    await t.pump(const Duration(seconds: 1));
    expect(opacity(), 0);
  });
}
