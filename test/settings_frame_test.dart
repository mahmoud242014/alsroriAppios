import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/common/themes.dart';
import 'package:alsrori_app/providers/user_provider.dart';
import 'package:alsrori_app/screens/feed/feed_sections_screen.dart' show debugSectionRequest;
import 'package:alsrori_app/screens/settings/settings_screen.dart';

import 'support/app_fonts.dart';

class _Disk extends AssetLoader {
  const _Disk();
  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async =>
      Map<String, dynamic>.from(jsonDecode(
          await File('$path/${locale.languageCode}-${locale.countryCode}.json')
              .readAsString()) as Map);
}

class _U extends UserNotifier {
  @override
  Map<String, dynamic> build() => {
        'user_id': '1',
        'user_fullname': 'Mahmoud Ali',
        'user_name': 'mahmoud',
        'user_picture': '',
        'user_email': 'probe@alsrori.com',
        'user_verified': '1',
      };
}

/// The settings screen as the phone draws it, dark and light: it is the screen the owner pointed at
/// when he said the app was read-only, so it is rendered rather than searched.
void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({'x-lang': 'ar'});
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadAppFonts();
    await loadIconFont();
    await EasyLocalization.ensureInitialized();
  });

  tearDown(() => debugSectionRequest = (e, q) => throw UnimplementedError());

  Future<void> shot(WidgetTester t, {required bool dark, required String file}) async {
    t.view.physicalSize = const Size(412 * 2, 900 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    debugSectionRequest = (endpoint, query) async => {
          'statusCode': 200,
          'body': {
            'status': 'success',
            'data': {
              'sections': {'blogs': 1, 'events': 1, 'forums': 1, 'games': 1, 'jobs': 1}
            }
          }
        };
    await t.pumpWidget(EasyLocalization(
      supportedLocales: const [Locale('ar', 'SA')],
      path: 'assets/translations',
      assetLoader: const _Disk(),
      fallbackLocale: const Locale('ar', 'SA'),
      startLocale: const Locale('ar', 'SA'),
      child: Builder(builder: (context) {
        return ProviderScope(
          overrides: [userProvider.overrideWith(() => _U())],
          child: RepaintBoundary(
            key: const ValueKey('frame'),
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: appTheme(context: context, isDark: dark),
              locale: const Locale('ar', 'SA'),
              localizationsDelegates: context.localizationDelegates,
              supportedLocales: context.supportedLocales,
              home: const Directionality(
                textDirection: ui.TextDirection.rtl,
                child: SettingsScreen(),
              ),
            ),
          ),
        );
      }),
    ));
    for (var i = 0; i < 30; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await t.pump(const Duration(milliseconds: 60));
    }
    await t.pump(const Duration(milliseconds: 300));
    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File(file).writeAsBytes(bytes!.buffer.asUint8List());
    });
  }

  testWidgets('settings, dark', (t) async {
    await shot(t, dark: true, file: '/downloads/settings_dark.png');
  });

  testWidgets('settings, light', (t) async {
    await shot(t, dark: false, file: '/downloads/settings_light.png');
  });
}
