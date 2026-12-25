import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/common/themes.dart' show appTheme;
import 'package:alsrori_app/screens/feed/live_host_screen.dart';
import 'package:alsrori_app/utilities/live_api.dart';

import 'support/app_fonts.dart';
import 'support/material_font.dart';

/// The studio as a phone draws it, in both languages, so the shape the client asked for can be
/// looked at before a build: the camera fills the screen and everything that starts the live sits
/// on top of it.
class _Disk extends AssetLoader {
  const _Disk();
  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async {
    final code = (locale.countryCode == null || locale.countryCode!.isEmpty)
        ? locale.languageCode
        : '${locale.languageCode}-${locale.countryCode}';
    final raw = await File('$path/$code.json').readAsString();
    return Map<String, dynamic>.from(jsonDecode(raw) as Map);
  }
}

Map<String, dynamic> _wrap(Object? data) => {
      'statusCode': 200,
      'body': {'status': 'success', 'data': data, 'timestamp': 1}
    };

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
    liveGet = (p, q) async => p == 'live/room'
        ? _wrap({'room': {}, 'me_id': '7', 'viewers': 0, 'likes': 0, 'members': [], 'comments': [], 'gifts_catalog': [], 'wallet': {}})
        : _wrap({
            'live_now': [],
            'top': [],
            'following': [],
            'categories': [
              {'category_id': '3', 'name': 'دردشة'},
              {'category_id': '4', 'name': 'ألعاب'},
            ],
            'total': 0,
          });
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
          home: LiveHostScreen(
            previewBuilder: (_) => Image.file(
              File('/downloads/camera_standin.png'),
              fit: BoxFit.cover,
              gaplessPlayback: true,
            ),
          ),
        )),
      ),
    ));
    for (var i = 0; i < 14; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await t.pump(const Duration(milliseconds: 40));
    }
    expect(find.byKey(const ValueKey('live_go')), findsOneWidget);
    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File(out).writeAsBytes(bytes!.buffer.asUint8List());
    });
    debugDisableShadows = true;
  }

  testWidgets('the studio in Arabic', (t) async {
    await shot(t, const Locale('ar', 'SA'), '/downloads/live_studio_ar.png');
  });

  testWidgets('the studio in English', (t) async {
    await shot(t, const Locale('en', 'US'), '/downloads/live_studio_en.png');
  });
}
