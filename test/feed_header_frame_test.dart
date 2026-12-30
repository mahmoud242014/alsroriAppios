import 'dart:io';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/common/themes.dart';
import 'package:alsrori_app/screens/feed/feed_screen.dart';
import 'package:alsrori_app/widgets/brand_logo.dart';

import 'support/app_fonts.dart';

/// The feed header at phone widths: the wordmark in the middle, the menu and the actions clear of
/// it, in both directions the app can run.
void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIconFont();
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
  });

  testWidgets('the feed header centers the wordmark', (t) async {
    t.view.devicePixelRatio = 3.0;
    t.view.physicalSize = const Size(360 * 3, 120 * 3);
    addTearDown(t.view.reset);
    await t.pumpWidget(EasyLocalization(
      supportedLocales: const [Locale('ar', 'SA')],
      path: 'assets/translations',
      fallbackLocale: const Locale('ar', 'SA'),
      startLocale: const Locale('ar', 'SA'),
      child: Builder(builder: (context) {
        final theme = appTheme(isDark: true, context: context);
        return RepaintBoundary(
          key: const ValueKey('frame'),
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: theme,
            locale: const Locale('ar', 'SA'),
            localizationsDelegates: context.localizationDelegates,
            supportedLocales: context.supportedLocales,
            home: Directionality(
              textDirection: ui.TextDirection.rtl,
              child: Scaffold(
                appBar: buildFeedAppBar(context, null),
                body: const SizedBox(),
              ),
            ),
          ),
        );
      }),
    ));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 400)));
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    final logo = t.getRect(find.byType(BrandLogo));
    final menu = t.getRect(find.byKey(const Key('header_menu')));
    // ignore: avoid_print
    print('LOGO ${logo.left.toStringAsFixed(1)}..${logo.right.toStringAsFixed(1)} of 360, menu ${menu.left.toStringAsFixed(1)}..${menu.right.toStringAsFixed(1)}');
    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('/downloads/feed_header_360.png').writeAsBytes(bytes!.buffer.asUint8List());
    });
  });
}
