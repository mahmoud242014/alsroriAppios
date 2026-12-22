import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/widgets/story_ref_card.dart';

/// How a story reply looks in the thread, at a 390pt phone, with the app's own Arabic font.
///
/// The widget tests use the test font, which has no Arabic glyphs, so this one loads Tajawal from
/// the app's assets and renders the card the way a phone draws it: the story above the words it
/// answers.
Future<void> _loadMaterialIcons() async {
  /* the icons font the app ships through uses-material-design: it is in the SDK cache, and a test
     starts without it, which draws the caption's icon as a box */
  final file = File('$flutterSdkMaterialFonts/MaterialIcons-Regular.otf');
  if (!file.existsSync()) return;
  final loader = FontLoader('MaterialIcons');
  loader.addFont(Future.value(ByteData.view(file.readAsBytesSync().buffer)));
  await loader.load();
}

Future<void> _loadTajawal() async {
  final loader = FontLoader('Tajawal');
  for (final file in [
    'assets/fonts/Tajawal/Tajawal-Regular.ttf',
    'assets/fonts/Tajawal/Tajawal-Medium.ttf',
    'assets/fonts/Tajawal/Tajawal-Bold.ttf',
  ]) {
    final bytes = File(file).readAsBytesSync();
    loader.addFont(Future.value(ByteData.view(bytes.buffer)));
  }
  await loader.load();
}

String get flutterSdkMaterialFonts {
  /* the SDK that runs this test owns the icons font; the path is derived, not guessed */
  final cache = Platform.environment['FLUTTER_ROOT'] ??
      File(Platform.resolvedExecutable).parent.parent.parent.parent.path;
  return '$cache/bin/cache/artifacts/material_fonts';
}

void main() {
  /* the frame needs the SDK's icons font: without it the caption's icon draws as a box and the
     golden would not match, so on a machine without it this test says so instead of going red */
  final iconsReady = File('$flutterSdkMaterialFonts/MaterialIcons-Regular.otf').existsSync();

  testWidgets('a story reply card at 390, in Arabic', skip: !iconsReady, (t) async {
    await _loadTajawal();
    await _loadMaterialIcons();
    t.view.physicalSize = const Size(390 * 3, 620 * 3);
    t.view.devicePixelRatio = 3.0;
    addTearDown(t.view.reset);

    final thumb = MemoryImage(File('test/fixtures_frame_thumb.png').readAsBytesSync());
    final card = storyCardOf({
      'story_card': <String, dynamic>{
        'media_id': 68,
        'story_id': 35,
        'source': 'photos/story-68.jpg',
        'is_video': false,
        'text': '',
        'owner_name': 'أحمد سالم',
        'owner_url': 'https://alsrori.com/ahmed',
        'alive': true,
      },
    })!;

    await t.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(fontFamily: 'Tajawal'),
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          backgroundColor: const Color(0xFFF0F2F5),
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Align(
                alignment: Alignment.topRight,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(right: 50, bottom: 4),
                      child: Text('أحمد سالم',
                          style: TextStyle(
                              fontFamily: 'Tajawal',
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: Colors.black87)),
                    ),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const CircleAvatar(radius: 20, child: Text('أ', style: TextStyle(fontSize: 16))),
                        const SizedBox(width: 10),
                        Flexible(
                          child: Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: Colors.grey.shade200,
                              borderRadius: BorderRadius.circular(18),
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                StoryRefCard(
                                  card: card,
                                  uploads: 'https://alsrori.com/content/uploads',
                                  imageProvider: (url) => thumb,
                                ),
                                const Text('شكرًا على القصة، حلوة جدًا',
                                    style: TextStyle(
                                        fontFamily: 'Tajawal',
                                        fontSize: 17,
                                        color: Colors.black87)),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ));
    /* a widget test decodes images in a real async zone, not in the fake clock, so the story
       thumbnail is warmed before the frame is taken */
    await t.runAsync(() async {
      await precacheImage(thumb, t.element(find.byType(MaterialApp)));
    });
    await t.pumpAndSettle();

    await expectLater(find.byType(MaterialApp),
        matchesGoldenFile('goldens/story_ref_390.png'));
  });
}
