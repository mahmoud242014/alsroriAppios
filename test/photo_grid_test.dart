import 'dart:convert';
import 'package:flutter/painting.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/widgets/photo_grid.dart';
import 'package:alsrori_app/widgets/photo_gallery.dart';

Widget _fake(String url) {
  final i = int.tryParse(url.split('/').last) ?? 0;
  final colors = [Colors.teal, Colors.indigo, Colors.orange, Colors.pink, Colors.green, Colors.brown];
  return Container(
    color: colors[i % colors.length].shade300,
    alignment: Alignment.center,
    child: Text('${i + 1}', style: const TextStyle(fontSize: 40, color: Colors.white)),
  );
}

List<Map> _photos(int n) => [for (var i = 0; i < n; i++) {'source': 'x/$i'}];

Widget _app(Widget child, {TextDirection dir = TextDirection.ltr}) => MaterialApp(
      home: Directionality(
        textDirection: dir,
        child: Scaffold(body: SingleChildScrollView(child: child)),
      ),
    );

final _px = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==');

void main() {
  testWidgets('grid layouts 1..7 photos (golden, 360 px wide)', (tester) async {
    tester.view.physicalSize = const Size(1080, 7800);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(Column(children: [
      for (final n in [1, 2, 3, 4, 5, 7])
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: PostPhotosGrid(photos: _photos(n), photoBuilder: _fake),
        ),
    ])));
    await expectLater(find.byType(Scaffold), matchesGoldenFile('goldens/photo_grid.png'));
    expect(find.text('+2'), findsOneWidget);
  });

  testWidgets('tap opens gallery at tapped index with counter', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(PostPhotosGrid(photos: _photos(4), photoBuilder: _fake, galleryProvider: (_) => MemoryImage(_px))));
    await tester.tap(find.byKey(const Key('photo_tile_2')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(PhotoGalleryScreen), findsOneWidget);
    expect(find.text('\u20663 / 4\u2069'), findsOneWidget);
  });

  testWidgets('RTL small screen does not overflow', (tester) async {
    tester.view.physicalSize = const Size(640, 1200);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(PostPhotosGrid(photos: _photos(5), photoBuilder: _fake), dir: TextDirection.rtl));
    expect(tester.takeException(), isNull);
  });
}
