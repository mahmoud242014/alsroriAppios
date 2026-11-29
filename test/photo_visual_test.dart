import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/widgets/photo_grid.dart';
import 'package:alsrori_app/widgets/photo_gallery.dart';

Future<void> _loadFonts() async {
  final root = '${Platform.environment['HOME']}/alsrori/flutter335/bin/cache/artifacts/material_fonts';
  Future<ByteData> bd(String f) async => ByteData.sublistView(await File('$root/$f').readAsBytes());
  final roboto = FontLoader('Roboto')
    ..addFont(bd('Roboto-Regular.ttf'))
    ..addFont(bd('Roboto-Medium.ttf'));
  await roboto.load();
  final icons = FontLoader('MaterialIcons')..addFont(bd('MaterialIcons-Regular.otf'));
  await icons.load();
}

final Map<String, MemoryImage> _imgs = {};
Future<void> _loadPhotos(WidgetTester t) async {
  await t.runAsync(() async {
    for (var i = 0; i < 7; i++) {
      _imgs['p/$i'] = MemoryImage(await File('test/fixtures/photo$i.jpg').readAsBytes());
    }
  });
}

Widget _photo(String url) => Image(image: _imgs[url]!, fit: BoxFit.cover, width: double.infinity, height: double.infinity);

List<Map> _photos(int n) => [for (var i = 0; i < n; i++) {'source': 'p/$i'}];

Widget _app(Widget child) => MaterialApp(
      theme: ThemeData(fontFamily: 'Roboto', useMaterial3: true),
      home: child,
    );

void main() {
  setUpAll(_loadFonts);

  testWidgets('grid with representative photos and real fonts', (tester) async {
    await _loadPhotos(tester);
    tester.view.physicalSize = const Size(1080, 7800);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(Scaffold(
      body: SingleChildScrollView(
        child: Column(children: [
          for (final n in [1, 2, 3, 4, 5, 7])
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: PostPhotosGrid(photos: _photos(n), photoBuilder: _photo),
            ),
        ]),
      ),
    )));
    await tester.runAsync(() async {
      for (final i in _imgs.values) {
        await precacheImage(i, tester.element(find.byType(Scaffold)));
      }
    });
    await tester.pump();
    await expectLater(find.byType(Scaffold), matchesGoldenFile('goldens/photo_grid_real.png'));
  });

  testWidgets('gallery opened from tile shows counter and close', (tester) async {
    await _loadPhotos(tester);
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(Scaffold(
      body: SingleChildScrollView(
        child: PostPhotosGrid(
            photos: _photos(7), photoBuilder: _photo, galleryProvider: (u) => _imgs[u]!),
      ),
    )));
    await tester.runAsync(() async {
      for (final i in _imgs.values) {
        await precacheImage(i, tester.element(find.byType(Scaffold)));
      }
    });
    await tester.tap(find.byKey(const Key('photo_tile_1')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 300)));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('\u20662 / 7\u2069'), findsOneWidget);
    await expectLater(find.byType(PhotoGalleryScreen), matchesGoldenFile('goldens/photo_gallery.png'));
  });
}
