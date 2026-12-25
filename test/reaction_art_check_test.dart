import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/widgets/site_reaction_art.dart';

void main() {
  testWidgets('the seven site pictures draw', (t) async {
    t.view.physicalSize = const Size(640, 120);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      home: RepaintBoundary(
        key: const ValueKey('frame'),
        child: Scaffold(
          backgroundColor: Colors.white,
          body: Center(
            child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
              for (final type in siteReactionTypes) SiteReactionImage(type: type, size: 40),
            ]),
          ),
        ),
      ),
    ));
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 300)));
    await t.pump(const Duration(milliseconds: 300));
    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('/downloads/reaction_art_check.png').writeAsBytes(bytes!.buffer.asUint8List());
    });
  });
}
