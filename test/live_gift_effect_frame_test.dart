import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/live_gifts.dart';
import 'package:alsrori_app/widgets/gift_overlay.dart';

import 'support/app_fonts.dart';

/// The gift effect as the phone draws it: the entrance, then the hold. Two pictures, so the effect
/// is judged from pixels instead of described.
void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIconFont();
  });

  testWidgets('the gift effect, entering and holding', (t) async {
    t.view.physicalSize = const Size(780, 1400);
    t.view.devicePixelRatio = 2.0;
    addTearDown(t.view.reset);

    /* no network in the harness: the artwork is a drawn rose, so the frame shows the effect's own
       shape rather than an empty image slot */
    giftArtBuilder = (url) => AspectRatio(
          aspectRatio: 1,
          child: DecoratedBox(
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(colors: [Color(0xFFFF5C8A), Color(0xFFB3164B)]),
            ),
            child: const Center(child: Icon(Icons.local_florist, color: Colors.white, size: 72)),
          ),
        );

    final c = GiftOverlayController()
      ..push(const LiveGiftEvent(
        id: '1',
        giftId: 'rose',
        from: 'Test Member Two',
        name: 'وردة',
        image: 'https://alsrori.com/gift.png',
      ));

    await t.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(),
      home: Directionality(
        textDirection: ui.TextDirection.rtl,
        child: RepaintBoundary(
          key: const ValueKey('frame'),
          child: Scaffold(
            backgroundColor: const Color(0xFF14161A),
            body: GiftOverlay(controller: c, muted: true, captionAtBandEdge: true, captionBottom: 120),
          ),
        ),
      ),
    ));
    await t.pump();

    Future<void> shot(String path) async {
      final boundary = t.renderObject<RenderRepaintBoundary>(find.byType(RepaintBoundary).first);
      await t.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 2.0);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        await File(path).writeAsBytes(bytes!.buffer.asUint8List());
      });
    }

    for (var i = 0; i < 2; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }
    await shot('/downloads/gift_effect_enter.png');
    /* mid-entry: the frame that shows the gift growing into place rather than appearing at once */
    for (var i = 0; i < 3; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }
    await shot('/downloads/gift_effect_mid.png');
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 120));
    }
    await shot('/downloads/gift_effect_hold.png');
  });
}
