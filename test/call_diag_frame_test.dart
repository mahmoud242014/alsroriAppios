import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/conversation/call_screen.dart';
import 'package:alsrori_app/utilities/call_engine.dart';

import 'package:flutter/services.dart';

import 'support/app_fonts.dart';

/* The panel line is where the call's own answer is read from a screenshot, so it has to be legible
   and complete at a phone's width: two 32-character app ids, the room, the uid, the return codes,
   the SDK's channel, the connection state and the peers count, none of them cut off. */
void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIconFont();
    /* the panel draws in the monospace family, which the test renderer has no font for: without
       this the line is a row of filled boxes and the picture cannot be read */
    final loader = FontLoader('monospace');
    for (final path in const [
      'assets/fonts/Poppins/Poppins-Regular.ttf',
      'assets/fonts/Poppins/Poppins-Bold.ttf',
    ]) {
      loader.addFont(Future.value(ByteData.view(File(path).readAsBytesSync().buffer)));
    }
    await loader.load();
  });

  testWidgets('the diagnostic line with both app ids in full', (t) async {
    t.view.physicalSize = const Size(1170, 2532);
    t.view.devicePixelRatio = 3.0;
    addTearDown(t.view.reset);
    final out = Platform.environment['DIAG_FRAME'] ?? '/downloads/call_diag_appids.png';

    const ticketApp = '0123456789abcdef0123456789abcdef';
    const otherApp = '0123456789abcdef0123456789abcdee';
    final engine = AgoraCallEngine();
    engine.debugAppIds(ticketApp, otherApp);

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
          diagnostics: engine.diagnostics,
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

    final line = t.renderObject<RenderParagraph>(
        find.byKey(const ValueKey('call_diagnostics_line')));
    // ignore: avoid_print
    print('diag box ${line.size.width.toStringAsFixed(1)}x${line.size.height.toStringAsFixed(1)} '
        'exceeded=${line.didExceedMaxLines}');
    expect(line.didExceedMaxLines, isFalse,
        reason: 'the app ids must not be cut off: the difference is one character');

    final boundary = t.renderObject<RenderRepaintBoundary>(find.byType(RepaintBoundary).first);
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 1.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File(out).writeAsBytes(bytes!.buffer.asUint8List());
    });
  });
}
