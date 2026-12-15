import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/widgets/like_sphere.dart';

/// Not an assertion test: it writes the mark at the two sizes it ships in, and the two moments of
/// its animation that are worth looking at, so a person can see what the app draws.
void main() {
  testWidgets('render the like mark', (t) async {
    t.view.devicePixelRatio = 4;
    t.view.physicalSize = const Size(960, 1280);
    addTearDown(t.view.reset);
    const key = ValueKey('shot');

    Widget sheet({required bool play}) => MaterialApp(
          home: Scaffold(
            backgroundColor: const Color(0xFFF2F4F7),
            body: Center(
              child: RepaintBoundary(
                key: key,
                child: Container(
                  color: const Color(0xFFF2F4F7),
                  padding: const EdgeInsets.all(12),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const Row(mainAxisSize: MainAxisSize.min, children: [
                      LikeSphere(size: 22),
                      SizedBox(width: 16),
                      LikeSphere(size: 30),
                    ]),
                    const SizedBox(height: 12),
                    LikeSphere(size: 60, play: play),
                  ]),
                ),
              ),
            ),
          ),
        );

    Future<void> shoot(String path) async {
      final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(key));
      await t.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 4);
        try {
          final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
          File(path).writeAsBytesSync(
              png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes));
        } finally {
          image.dispose();
        }
      });
    }

    await t.pumpWidget(sheet(play: true));
    await t.pump();
    await shoot('/tmp/like-static.png');

    await t.pump(const Duration(milliseconds: 130));
    await shoot('/tmp/like-pop.png');

    await t.pump(const Duration(milliseconds: 380));
    await shoot('/tmp/like-shine.png');
  });
}
