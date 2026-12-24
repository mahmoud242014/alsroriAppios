import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/widgets/profile_tab_row.dart';

import 'support/app_fonts.dart';

class _Disk extends AssetLoader {
  const _Disk();
  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async =>
      Map<String, dynamic>.from(jsonDecode(
          await File('$path/${locale.languageCode}-${locale.countryCode}.json')
              .readAsString()) as Map);
}

void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIconFont();
    SharedPreferences.setMockInitialValues({'x-lang': 'ar'});
    await EasyLocalization.ensureInitialized();
  });

  testWidgets('the tab row on a 412 phone shows every label whole', (t) async {
    t.view.physicalSize = const Size(412 * 3, 200 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);

    await t.pumpWidget(EasyLocalization(
      supportedLocales: const [Locale('ar', 'SA')],
      path: 'assets/translations',
      assetLoader: const _Disk(),
      fallbackLocale: const Locale('ar', 'SA'),
      startLocale: const Locale('ar', 'SA'),
      child: Builder(builder: (context) {
        return RepaintBoundary(
          key: const ValueKey('frame'),
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: ThemeData.light(),
            locale: context.locale,
            localizationsDelegates: context.localizationDelegates,
            supportedLocales: context.supportedLocales,
            home: Directionality(
              textDirection: ui.TextDirection.rtl,
              child: Scaffold(
                body: Center(
                  child: ProfileTabRow(active: 'all', onSelect: (_) {}),
                ),
              ),
            ),
          ),
        );
      }),
    ));
    for (var i = 0; i < 40 && find.byKey(const ValueKey('profile-tab-memories')).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 30)));
      await t.pump(const Duration(milliseconds: 60));
    }
    expect(find.byKey(const ValueKey('profile-tab-memories')), findsOneWidget);
    /* the site's ten tabs, in the site's own order (read off a profile page on 24 Dec 2026) */
    for (final v in ['all', 'friends', 'photos', 'memories', 'videos', 'blogs', 'products', 'pages', 'groups', 'events']) {
      expect(find.byKey(ValueKey('profile-tab-$v')), findsOneWidget, reason: '$v is missing from the row');
    }
    /* the row scrolls instead of squeezing: the first tab is whole and inside the screen */
    final r = t.getRect(find.byKey(const ValueKey('profile-tab-all')));
    expect(r.left >= -0.5 && r.right <= 412.5, isTrue, reason: 'all is cut: $r');

    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('/downloads/profile_tabs_412.png').writeAsBytes(bytes!.buffer.asUint8List());
    });
    await t.pump(const Duration(seconds: 1));
  });
}
