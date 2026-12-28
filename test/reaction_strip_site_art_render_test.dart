import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_fonts.dart';

/// The reaction strip as the app will draw it now: the site's own SVG files (downloaded from
/// alsrori.com/content/themes/default/images/arx/), at the strip's real sizes, sitting on the
/// action row the way it does on a post.
void main() {
  setUpAll(() async {
    await loadAppFonts();
  });

  testWidgets('the strip with the site art', (tester) async {
    debugDisableShadows = false;
    tester.view.physicalSize = const Size(360 * 2, 240 * 2);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);

    const types = ['like', 'love', 'haha', 'wow', 'sad', 'angry', 'yay'];
    final svgs = {
      for (final t in types) t: File('test/fixtures/reactions/$t.svg').readAsStringSync(),
    };

    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(brightness: Brightness.dark, scaffoldBackgroundColor: const Color(0xFF1C1C1E)),
      home: Directionality(
        textDirection: ui.TextDirection.rtl,
        child: Scaffold(
          body: Center(
            child: RepaintBoundary(
              key: const ValueKey('frame'),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                /* the pill: seven faces, 36 wide, the love with its glow */
                Container(
                  height: 46,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  decoration: BoxDecoration(
                    color: const Color(0xFF2C2C2E),
                    borderRadius: BorderRadius.circular(23),
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    for (final t in types)
                      SizedBox(
                        width: 36,
                        child: Center(
                          child: t == 'love'
                              ? DecoratedBox(
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    boxShadow: [
                                      BoxShadow(
                                          color: const Color(0xFFB14BFF).withValues(alpha: 0.55),
                                          blurRadius: 18,
                                          spreadRadius: 2),
                                    ],
                                  ),
                                  child: SvgPicture.string(svgs[t]!, width: 30, height: 30),
                                )
                              : SvgPicture.string(svgs[t]!, width: 30, height: 30),
                        ),
                      ),
                  ]),
                ),
                const SizedBox(height: 2),
                /* the action row underneath, so the gap reads the way it will on the card */
                Container(
                  height: 40,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(children: [
                    const SizedBox(width: 8),
                    const Text('أحبته',
                        style: TextStyle(fontSize: 14, color: Colors.white)),
                    const SizedBox(width: 6),
                    SvgPicture.string(svgs['love']!, width: 18, height: 18),
                    const Spacer(),
                    const Text('تعليق', style: TextStyle(fontSize: 14, color: Colors.grey)),
                    const SizedBox(width: 18),
                    const Text('مشاركة', style: TextStyle(fontSize: 14, color: Colors.grey)),
                  ]),
                ),
              ]),
            ),
          ),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 300));

    final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('/downloads/reaction_strip_site_art.png').writeAsBytes(bytes!.buffer.asUint8List());
    });
    debugDisableShadows = true;
  });
}
