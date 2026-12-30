import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/screens/loading/loading_screen.dart';

/// Renders the splash in both modes, so the dark plate behind the logo can be looked at before a
/// build carries it. The saved mode is injected the same way the app reads it.
void main() {
  for (final dark in [true, false]) {
    testWidgets('splash ${dark ? 'dark' : 'light'}', (tester) async {
      tester.view.physicalSize = const Size(412 * 3, 892 * 3);
      tester.view.devicePixelRatio = 3;
      await tester.pumpWidget(RepaintBoundary(key: const ValueKey('shot'), child: LoadingScreen(debugDark: dark)));
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 400)));
      await tester.pump(const Duration(milliseconds: 300));
      final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('shot')));
      await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 1.5);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        File('/downloads/splash_${dark ? 'dark' : 'light'}.png')
            .writeAsBytesSync(bytes!.buffer.asUint8List());
      });
    });
  }
}
