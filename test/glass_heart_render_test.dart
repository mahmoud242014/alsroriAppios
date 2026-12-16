import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/widgets/glass_heart.dart';

/// Renders the shipped widget at the sizes the reaction strip and the site use, so the drawing can
/// be looked at rather than assumed. Writes /tmp/heart_flutter.png.
void main() {
  testWidgets('glass heart renders at 512, 96, 22 and 18', (t) async {
    t.view.physicalSize = const Size(760, 560);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Material(
        color: const Color(0xFF1A1A1D),
        child: Center(
          child: RepaintBoundary(
            key: const ValueKey('shot'),
            child: Container(
              color: const Color(0xFF1A1A1D),
              width: 720,
              height: 520,
              child: const Wrap(
                alignment: WrapAlignment.start,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 18,
                runSpacing: 14,
                children: [
                  GlassHeart(size: 420, play: false),
                  GlassHeart(size: 96, play: false),
                  GlassHeart(size: 48, play: false),
                  GlassHeart(size: 22, play: false),
                  GlassHeart(size: 18, play: false),
                ],
              ),
            ),
          ),
        ),
      ),
    ));
    await t.pump(const Duration(milliseconds: 50));
    final boundary =
        t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('shot')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 1.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      File('/tmp/heart_flutter.png').writeAsBytesSync(bytes!.buffer.asUint8List());
      // ignore: avoid_print
      print('WROTE /tmp/heart_flutter.png ${image.width}x${image.height}');
    });
  });
}
