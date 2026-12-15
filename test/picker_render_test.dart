import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/widgets/post_card.dart' show reactionVisuals;
import 'package:alsrori_app/widgets/reaction_strip.dart';

import 'support/app_fonts.dart';

/// What the site's picker prints for each reaction, read off the served page.
const Map<String, String> _siteWords = {
  'like': 'إعجاب',
  'love': 'أحببته',
  'haha': 'هاهاها',
  'wow': 'واو',
  'sad': 'حزين',
  'angry': 'غاضب',
  'yay': 'يااه',
};

void main() {
  setUpAll(loadAppFonts);

  test('the bundle carries the site words and none of the old ones', () {
    final ar = jsonDecode(File('assets/translations/ar-SA.json').readAsStringSync())
        as Map<String, dynamic>;
    for (final e in _siteWords.entries) {
      expect(ar['React:${e.key}'], e.value, reason: e.key);
    }
    const old = {'like': 'أعجبني', 'haha': 'هههه', 'sad': 'أحزني', 'angry': 'أغضبني', 'yay': 'ياي'};
    for (final e in old.entries) {
      expect(ar['React:${e.key}'], isNot(e.value), reason: e.key);
    }
  });

  testWidgets('render the app reaction picker', (t) async {
    t.view.physicalSize = const Size(1170, 1500);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    const shot = ValueKey('shot');

    final app = MaterialApp(
      debugShowCheckedModeBanner: false,
      /* the overlay is where the picker lives, so the app-level direction is what it inherits */
      builder: (context, child) =>
          Directionality(textDirection: ui.TextDirection.rtl, child: child!),
      theme: ThemeData(scaffoldBackgroundColor: const Color(0xFF1B1D21)),
      home: Directionality(
        textDirection: ui.TextDirection.rtl,
        child: Scaffold(
          body: Center(
            child: Builder(builder: (inner) {
              final controller = ReactionStripController();
              addTearDown(controller.dismiss);
              WidgetsBinding.instance.addPostFrameCallback((_) {
                controller.show(
                  inner,
                  anchor: const Rect.fromLTWH(120, 380, 60, 40),
                  types: _siteWords.keys.toList(),
                  selected: null,
                  look: (type) {
                    final v = reactionVisuals(type);
                    return (
                      icon: v.$1,
                      color: v.$3,
                      label: _siteWords[type] ?? ''
                    );
                  },
                  onPick: (_) {},
                );
              });
              return const SizedBox(width: 390, height: 360);
            }),
          ),
        ),
      ),
    );

    await t.pumpWidget(RepaintBoundary(key: shot, child: app));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    /* the reaction pictures decode off the frame loop, so give them a real moment */
    await t.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 500));
    });
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));

    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(shot));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 3);
      try {
        final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
        File('/tmp/app-picker.png').writeAsBytesSync(
            png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes));
      } finally {
        image.dispose();
      }
    });
  });
}
