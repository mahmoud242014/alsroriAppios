import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/conversation/call_screen.dart';

import 'support/app_fonts.dart';

/// The call surface at a phone's own size, so its measurements are judged from pixels.
void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIconFont();
  });

  testWidgets('the call surface', (t) async {
    t.view.physicalSize = const Size(1170, 2532);
    t.view.devicePixelRatio = 3.0;
    addTearDown(t.view.reset);
    final out = Platform.environment['CALL_FRAME'] ?? '/downloads/call_size_before.png';

    await t.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(),
      home: RepaintBoundary(
        key: const ValueKey('frame'),
        child: CallScreen(
          peerName: 'Test Peer',
          peerAvatar: '',
          kind: CallKind.video,
          stage: CallStage.connected,
          remoteBuilder: () => const ColoredBox(color: Color(0xFF20242B)),
          localBuilder: () => const ColoredBox(color: Color(0xFF39404A)),
          onMute: (_) {},
          onSpeaker: (_) {},
          onCamera: (_) {},
          onFlipCamera: () {},
          onHangUp: () {},
          onGift: () {},
          onLook: (_) async {},
        ),
      ),
    ));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));

    final boundary = t.renderObject<RenderRepaintBoundary>(find.byType(RepaintBoundary).first);
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 1.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File(out).writeAsBytes(bytes!.buffer.asUint8List());
    });
    /* the measurements the size work is judged on */
    for (final key in ['call_peer_name', 'call_status', 'call_mute', 'call_end']) {
      final r = t.getRect(find.byKey(ValueKey(key)));
      // ignore: avoid_print
      print('$key ${r.width.toStringAsFixed(1)}x${r.height.toStringAsFixed(1)} at y=${r.top.toStringAsFixed(1)}');
    }
    final looks = t.getRect(find.byKey(const ValueKey('call_look_soft')));
    // ignore: avoid_print
    print('call_look_soft ${looks.width.toStringAsFixed(1)}x${looks.height.toStringAsFixed(1)}');
  });
}
