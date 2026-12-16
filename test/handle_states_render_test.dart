import 'dart:io';

import 'package:flutter/services.dart';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/settings/handle_request_view.dart';
import 'package:alsrori_app/utilities/user_identity.dart';

/// The four states at iPhone size, Arabic, right to left. Writes one PNG per state.
Future<void> loadArabic() async {
  final loader = FontLoader('Tajawal');
  for (final f in ['Tajawal-Regular.ttf', 'Tajawal-Bold.ttf']) {
    final data = await rootBundle.load('assets/fonts/Tajawal/$f');
    loader.addFont(Future.value(data));
  }
  await loader.load();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  Future<void> shoot(WidgetTester t, HandleState state, String file) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    await loadArabic();
    await t.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF18191A),
        fontFamily: 'Tajawal',
      ),
      home: RepaintBoundary(
        key: const ValueKey('shot'),
        child: HandleRequestView(state: state),
      ),
    ));
    await t.pump();
    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('shot')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      File(file).writeAsBytesSync(bytes!.buffer.asUint8List());
      // ignore: avoid_print
      print('WROTE $file');
    });
  }

  testWidgets('pending', (t) => shoot(t,
      HandleState.parse({'verified': true, 'handle_approved': false, 'pending': {'requested': 'mahmoud_ali', 'time': '2026-12-16 23:00'}}),
      '/tmp/handle_pending.png'));

  testWidgets('approved while pending', (t) => shoot(t,
      HandleState.parse({'verified': true, 'handle_approved': true, 'handle': 'mahmoud', 'pending': {'requested': 'mahmoud_ali', 'time': '2026-12-16 23:00'}}),
      '/tmp/handle_approved_pending.png'));

  testWidgets('unverified', (t) => shoot(t,
      HandleState.parse({'verified': false}), '/tmp/handle_unverified.png'));

  testWidgets('ready to request', (t) => shoot(t,
      HandleState.parse({'verified': true, 'handle_approved': false}), '/tmp/handle_ready.png'));
}
