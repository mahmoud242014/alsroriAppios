/* Renders the reaction skins for inspection: the verified crystal heart and glossy like, and the
   classic love and like an ordinary member keeps. Not a behaviour test. */
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/widgets/crystal_heart.dart';
import 'package:alsrori_app/widgets/like_sphere.dart';
import 'package:alsrori_app/widgets/reaction_art.dart';
import 'package:alsrori_app/widgets/reaction_strip.dart';

Future<void> _shoot(WidgetTester t, Widget child, String path) async {
  t.view.physicalSize = const Size(1200, 900);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
  await t.pumpWidget(RepaintBoundary(
    key: const ValueKey('shot'),
    child: Directionality(
      textDirection: TextDirection.ltr,
      child: Material(child: child),
    ),
  ));
  await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 400)));
  await t.pump(const Duration(milliseconds: 700));
  final boundary =
      t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('shot')));
  await t.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 1.0);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File(path).writeAsBytesSync(bytes!.buffer.asUint8List());
  });
  await t.pumpWidget(const SizedBox.shrink());
}

Widget _classic(String type, double size) {
  final bytes = reactionPngBytes(type);
  if (bytes == null) return const SizedBox.shrink();
  return Image.memory(bytes, width: size, height: size, gaplessPlayback: true);
}

void main() {
  testWidgets('skins', (t) async {
    await _shoot(
      t,
      Container(
        color: const Color(0xFF1A1A1D),
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const CrystalHeart(size: 260, reducedMotion: true),
            const SizedBox(height: 24),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const CrystalHeart(size: 96, reducedMotion: true),
                const SizedBox(width: 24),
                const CrystalHeart(size: 48, reducedMotion: true),
                const SizedBox(width: 24),
                const CrystalHeart(size: 24, reducedMotion: true),
                const SizedBox(width: 40),
                const LikeSphere(size: 48),
                const SizedBox(width: 24),
                _classic('love', 48),
                const SizedBox(width: 24),
                _classic('like', 48),
              ],
            ),
          ],
        ),
      ),
      '/downloads/skins-verified.png',
    );
  });

  testWidgets('count rows', (t) async {
    final splitPost = <String, dynamic>{
      'reactions_split': {
        'like': {'verified': 3, 'ordinary': 12},
        'love': {'verified': 2, 'ordinary': 0},
      },
    };
    final plainPost = <String, dynamic>{};
    Widget row(Map post, String label) => Row(children: [
          ReactionCountBadges(
            payload: post,
            type: 'like',
            size: 20,
            countStyle: const TextStyle(fontSize: 12, color: Colors.grey),
          ),
          const SizedBox(width: 8),
          ReactionCountBadges(
            payload: post,
            type: 'love',
            size: 20,
            countStyle: const TextStyle(fontSize: 12, color: Colors.grey),
          ),
          const SizedBox(width: 8),
          Text(label, style: const TextStyle(fontSize: 12, color: Colors.grey)),
        ]);
    await _shoot(
      t,
      Container(
        color: const Color(0xFFF0F2F5),
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            row(splitPost, 'like 3 verified + 12 ordinary, love 2 verified'),
            const SizedBox(height: 18),
            row(plainPost, 'no breakdown in the payload: one face each'),
          ],
        ),
      ),
      '/downloads/skins-counts.png',
    );
  });
}
