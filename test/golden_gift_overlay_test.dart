import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/live_gifts.dart';
import 'support/app_fonts.dart';
import 'package:alsrori_app/widgets/gift_overlay.dart';

/// The gift over the live picture, at the size and in the place the admin row asks for. The
/// artwork here is the fallback mark, because a golden cannot fetch a picture.
void main() {
  setUpAll(loadAppFonts);

  testWidgets('gift at large, held', (t) async {
    t.view.physicalSize = const Size(1080, 1920);
    t.view.devicePixelRatio = 3.0;
    addTearDown(t.view.reset);
    final c = GiftOverlayController();
    await t.pumpWidget(MaterialApp(
      theme: arabicTheme(),
      home: Scaffold(
        backgroundColor: const Color(0xFF20242B),
        body: Stack(children: [
          Positioned.fill(
            child: Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFF2B3A55), Color(0xFF7A4E63)],
                ),
              ),
            ),
          ),
          Positioned.fill(child: GiftOverlay(controller: c)),
        ]),
      ),
    ));
    c.push(const LiveGiftEvent(
      id: '1',
      giftId: '10',
      name: 'اسد',
      from: 'سارة',
      look: GiftLook(size: 'large', enterFrom: 'top', exitTo: 'centre', seconds: 8),
    ));
    await t.pump();
    await t.pump(const Duration(milliseconds: 700));
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/gift_overlay_large.png'));
    c.clear();
  });
}
