import 'dart:io';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/common/themes.dart';
import 'package:alsrori_app/widgets/live_room_ui.dart';

import 'support/app_fonts.dart';

/// The live room's own words, at the sizes the room draws them: the host line under the name and the
/// join notice. A picture of the two, so a broken glyph on a phone can be compared with the render.
void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIconFont();
  });

  testWidgets('the live room text', (t) async {
    t.view.physicalSize = const Size(780, 1120);
    t.view.devicePixelRatio = 2.0;
    addTearDown(t.view.reset);
    await t.pumpWidget(EasyLocalization(
      supportedLocales: const [Locale('ar', 'SA')],
      path: 'assets/translations',
      fallbackLocale: const Locale('ar', 'SA'),
      startLocale: const Locale('ar', 'SA'),
      child: Builder(
        builder: (context) => MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: appTheme(context: context, isDark: true),
          locale: context.locale,
          localizationsDelegates: context.localizationDelegates,
          supportedLocales: context.supportedLocales,
          home: Directionality(
            textDirection: ui.TextDirection.rtl,
            child: RepaintBoundary(
              key: const ValueKey('frame'),
              child: Scaffold(
                backgroundColor: const Color(0xFF101114),
                body: SafeArea(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    LiveStageTopBar(
                      hostName: 'Mahmoud Ali',
                      viewers: 1,
                      elapsed: '02:01:58',
                      verified: true,
                      flat: true,
                      onClose: () {},
                    ),
                    const SizedBox(height: 24),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Column(children: const [
                        LiveCommentLine(id: 'c1', name: 'Call Test', text: 'jinx'),
                        LiveCommentLine(id: 'c2', name: 'محمود علي', text: '000', level: 'LV8', isHost: true),
                        LiveNoticeLine(id: 'n1', name: 'Mahmoud Ali', level: '8'),
                      ]),
                    ),
                  ]),
                ),
              ),
            ),
          ),
        ),
      ),
    ));
    for (var i = 0; i < 8; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump(const Duration(milliseconds: 40));
    }
    // ignore: avoid_print
    // ignore: avoid_print
    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('/downloads/live_text.png').writeAsBytes(bytes!.buffer.asUint8List());
    });
  });
}
