import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/live_gifts.dart';
import 'package:alsrori_app/widgets/gift_overlay.dart';
import 'support/app_fonts.dart';

/// The gift at every size the admin page offers, drawn with a real wide picture and a real tall
/// one, over the shape a phone's live picture has. The golden is the proof that no size pushes the
/// artwork out of the picture: the picture here is 1080x1440 inside a 1080x1920 phone.
void main() {
  setUpAll(loadAppFonts);

  final wide = File('test/fixtures/gift_wide.png').readAsBytesSync();
  final tall = File('test/fixtures/gift_tall.png').readAsBytesSync();

  setUp(() => giftArtBuilder = (url) => Image.memory(
        url.contains('tall') ? tall : wide,
        fit: BoxFit.contain,
        gaplessPlayback: true,
      ));
  tearDown(() => giftArtBuilder = null);

  for (final size in ['small', 'medium', 'large', 'xlarge']) {
    for (final shape in ['wide', 'tall']) {
      testWidgets('gift $size, $shape artwork', (t) async {
        t.view.physicalSize = const Size(1080, 1920);
        t.view.devicePixelRatio = 3.0;
        addTearDown(t.view.reset);
        final c = GiftOverlayController();
        await t.pumpWidget(MaterialApp(
          theme: arabicTheme(),
          home: Scaffold(
            backgroundColor: const Color(0xFF20242B),
            body: Column(children: [
              SizedBox(
                height: 480,
                child: Stack(children: [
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
              /* the room's own control row, under the picture, where the app puts it: the gift and
                 its caption must never reach it */
              Container(height: 40, color: const Color(0xCC101418)),
              const Spacer(),
              Container(height: 80, color: const Color(0xFF101418)),
            ]),
          ),
        ));
        c.push(LiveGiftEvent(
          id: '1',
          giftId: '10',
          name: 'اسد',
          from: 'سارة',
          media: shape == 'tall' ? 'tall.png' : 'wide.png',
          look: GiftLook(size: size, enterFrom: 'top', exitTo: 'centre', seconds: 8),
        ));
        await t.pump();
        await t.pump(const Duration(milliseconds: 700));
        /* the artwork decodes on a real async turn: without this the first golden of a run
           captures an empty frame and the picture never reaches the file */
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
        await t.pump();
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/gift_${size}_${shape}.png'),
        );
        c.clear();
      });
    }
  }
}
