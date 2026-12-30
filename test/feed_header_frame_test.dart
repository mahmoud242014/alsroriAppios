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
    /* the wordmark is an asset and decodes on real time: without this the shot shows an empty box */
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 600)));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    final logo = t.getRect(find.byType(BrandLogo));
    final menu = t.getRect(find.byKey(const Key('header_menu')));
    // ignore: avoid_print
    print('LOGO ${logo.left.toStringAsFixed(1)}..${logo.right.toStringAsFixed(1)} of 360, menu ${menu.left.toStringAsFixed(1)}..${menu.right.toStringAsFixed(1)}');
    /* the mark is in the middle of the bar, not pushed to either side */
    final add = t.getRect(find.byKey(const Key('header_add')));
    /* centered between the last action and the menu, clear of both */
    expect((logo.center.dx - (add.right + menu.left) / 2).abs(), lessThan(10),
        reason: 'the wordmark must sit in the middle of the space left by the menu and the actions');
    expect(logo.right, lessThan(menu.left - 8));
    expect(logo.left, greaterThan(add.right + 4));
    expect(logo.width, lessThanOrEqualTo(96));
    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
    Future<void> shot(String path) async {
      final b = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
      await t.runAsync(() async {
        final image = await b.toImage(pixelRatio: 2.0);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        await File(path).writeAsBytes(bytes!.buffer.asUint8List());
      });
    }

    await shot('/downloads/feed_header_360.png');

    /* the same header on the narrowest phone the app supports */
    t.view.physicalSize = const Size(320 * 3, 120 * 3);
    await t.pump();
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await t.pump();
    final narrow = t.getRect(find.byType(BrandLogo));
    final narrowMenu = t.getRect(find.byKey(const Key('header_menu')));
    // ignore: avoid_print
    print('LOGO 320: ${narrow.left.toStringAsFixed(1)}..${narrow.right.toStringAsFixed(1)}, menu ${narrowMenu.left.toStringAsFixed(1)}');
    final narrowAdd = t.getRect(find.byKey(const Key('header_add')));
    expect(narrow.left, greaterThan(narrowAdd.right + 2),
        reason: 'the mark must not slide under the first action at 320');
    expect(narrow.right, lessThan(narrowMenu.left - 4), reason: 'the mark must not reach the menu at 320');
    expect(narrow.width, lessThanOrEqualTo(96));
    await shot('/downloads/feed_header_320.png');
  });
}
