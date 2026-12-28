import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/common/themes.dart' show appTheme;
import 'package:alsrori_app/screens/settings/app_icon_screen.dart';

import 'support/app_fonts.dart';
import 'support/material_font.dart';

class _Disk extends AssetLoader {
  const _Disk();
  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async {
    final code = (locale.countryCode == null || locale.countryCode!.isEmpty)
        ? locale.languageCode
        : '${locale.languageCode}-${locale.countryCode}';
    return Map<String, dynamic>.from(
        jsonDecode(await File('$path/$code.json').readAsString()) as Map);
  }
}

void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIconFont();
    SharedPreferences.setMockInitialValues({'x-lang': 'ar'});
    await EasyLocalization.ensureInitialized();
  });

  Future<void> shot(WidgetTester t, Locale locale, String out) async {
    debugDisableShadows = false;
    t.view.physicalSize = const Size(780, 1688);
    t.view.devicePixelRatio = 2.0;
    addTearDown(t.view.reset);
    await t.pumpWidget(RepaintBoundary(
      key: const ValueKey('frame'),
      child: EasyLocalization(
        supportedLocales: const [Locale('ar', 'SA'), Locale('en', 'US')],
        path: 'assets/translations',
        assetLoader: const _Disk(),
        fallbackLocale: const Locale('en', 'US'),
        startLocale: locale,
        child: Builder(builder: (context) => MaterialApp(
          locale: context.locale,
          supportedLocales: context.supportedLocales,
          localizationsDelegates: context.localizationDelegates,
          theme: appTheme(isDark: true, context: context),
          debugShowCheckedModeBanner: false,
          home: const AppIconScreen(),
        )),
      ),
    ));
    for (var i = 0; i < 14; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await t.pump(const Duration(milliseconds: 40));
    }
    expect(find.byKey(const Key('app_icon_grid')), findsOneWidget);
    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File(out).writeAsBytes(bytes!.buffer.asUint8List());
    });
    debugDisableShadows = true;
  }

  testWidgets('the icon picker in Arabic', (t) async {
    await shot(t, const Locale('ar', 'SA'), '/downloads/app_icon_ar.png');
  });

  testWidgets('the icon picker in English', (t) async {
    await shot(t, const Locale('en', 'US'), '/downloads/app_icon_en.png');
  });
}
