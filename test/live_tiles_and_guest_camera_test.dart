import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/widgets/live_room_ui.dart';

/// Two people in a room share the stage: equal tiles, each half the width and the full height the
/// stage gives them. Square tiles left a black hole under them on a screen that is all picture.
void main() {
  testWidgets('two people get two equal tiles side by side, filling the stage', (t) async {
    t.view.physicalSize = const Size(390 * 3, 844 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);

    await t.pumpWidget(const MaterialApp(
      home: Scaffold(
        backgroundColor: Colors.black,
        body: RepaintBoundary(
          key: const ValueKey('frame'),
          child: SizedBox(
          height: 380,
          width: 390,
          child: LiveStageGrid(tiles: [
            LiveTile(id: '1', name: 'Host', isHost: true),
            LiveTile(id: '2', name: 'Guest'),
          ]),
        ),
        ),
      ),
    ));
    await t.pump();

    final host = t.getRect(find.byKey(const ValueKey('live_tile_host')));
    final guest = t.getRect(find.byKey(const ValueKey('live_tile_2')));

    expect(host.size, guest.size, reason: 'the two tiles are the same size');
    expect(host.width, closeTo((390 - 6 - 16) / 2, 1.0), reason: 'each tile is half the width');
    expect(host.height, closeTo(380 - 104, 1.0),
        reason: 'the tile takes the stage height, not its width: no black hole underneath');
    expect(host.height, greaterThan(host.width), reason: 'tall, the way two seats in a room read');
    expect(host.center.dy, closeTo(guest.center.dy, 0.5), reason: 'side by side, not stacked');
    expect(host.right, lessThanOrEqualTo(guest.left), reason: 'the guest is beside the host');

    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('/downloads/live_two_square_tiles.png').writeAsBytes(bytes!.buffer.asUint8List());
    });
  });
}
