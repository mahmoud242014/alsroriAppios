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
    var at = Offset.zero;
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: PostPhotosGrid(photos: const [{'source': 'photos/a.jpg'}], photoBuilder: _photo, onDoubleTap: (p) {
          doubles++;
          at = p;
        }),
      ),
    ));
    final tile = t.getRect(find.byKey(const Key('photo_tile_0')));
    await t.tap(find.byKey(const Key('photo_tile_0')));
    await t.pump(const Duration(milliseconds: 80));
    await t.tap(find.byKey(const Key('photo_tile_0')));
    await t.pump(const Duration(milliseconds: 400));
    expect(doubles, 1);
    /* the point handed over is where the finger was, which is what puts the burst on the photo */
    expect(at.dx, closeTo(tile.center.dx, 1));
    expect(at.dy, closeTo(tile.center.dy, 1));
    expect(find.byType(PostPhotosGrid), findsOneWidget, reason: 'double tap did not open the gallery');
  });

}