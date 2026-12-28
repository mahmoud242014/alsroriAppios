import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/common/themes.dart' show appTheme;
import 'package:alsrori_app/screens/feed/developer_portal_screen.dart';
import 'package:alsrori_app/utilities/developer_api.dart';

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

/// The developer portal as the app draws it, from the site's own answers: the list, the form, and
/// the one screen that matters most — the key the site will never show again.
void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIconFont();
    SharedPreferences.setMockInitialValues({'x-lang': 'ar'});
    await EasyLocalization.ensureInitialized();
  });

  Map<String, dynamic> ok(Object? data) =>
      {'statusCode': 200, 'body': {'status': 'success', 'message': '', 'data': data}};

  Future<void> shot(WidgetTester t, String out, Widget home, {String? tapKey}) async {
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
        fallbackLocale: const Locale('ar', 'SA'),
        startLocale: const Locale('ar', 'SA'),
        child: Builder(builder: (context) => MaterialApp(
          locale: context.locale,
          supportedLocales: context.supportedLocales,
          localizationsDelegates: context.localizationDelegates,
          theme: appTheme(isDark: true, context: context),
          debugShowCheckedModeBanner: false,
          home: home,
        )),
      ),
    ));
    for (var i = 0; i < 12; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await t.pump(const Duration(milliseconds: 40));
    }
    if (tapKey != null) {
      await t.tap(find.byKey(ValueKey(tapKey)));
      for (var i = 0; i < 8; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
        await t.pump(const Duration(milliseconds: 40));
      }
    }
    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File(out).writeAsBytes(bytes!.buffer.asUint8List());
    });
    debugDisableShadows = true;
  }

  testWidgets('the app list', (t) async {
    developerCall = (endpoint, body) async => ok([
          {
            'id': 7,
            'name': 'Alsrori Bot',
            'description': 'ينشر على الحائط ويقرا الإشعارات',
            'domain': 'example.test',
            'category_name': 'الرسائل',
            'key_last4': '9f2c',
          },
          {
            'id': 9,
            'name': 'متجر السروري',
            'description': 'ربط المنتجات بالمخزون',
            'category_name': 'التجارة',
            'key_last4': '41ab',
          },
        ]);
    await shot(t, '/downloads/developer_list.png', const DeveloperPortalScreen());
  });

  testWidgets('the new app form', (t) async {
    developerCall = (endpoint, body) async {
      if (endpoint == 'feed/developer/categories') {
        return ok([
          {'id': 1, 'name': 'Business and Pages'},
          {'id': 2, 'name': 'التجارة'},
          {'id': 3, 'name': 'الألعاب'},
        ]);
      }
      return ok(const []);
    };
    await shot(t, '/downloads/developer_form.png', const DeveloperAppFormScreen());
  });

  testWidgets('the key that is shown once', (t) async {
    developerCall = (endpoint, body) async {
      if (endpoint == 'feed/developer/apps/7/keys') {
        return ok({'key': 'al_live_9f2c41ab77de01c4a5e8b3d6f0a2c7e1', 'shown_once': true});
      }
      if (endpoint == 'feed/developer/apps/7') {
        return ok({
          'id': 7,
          'name': 'Alsrori Bot',
          'description': 'ينشر على الحائط ويقرا الإشعارات',
          'domain': 'example.test',
          'redirect_url': 'https://alsrori.com/oauth',
          'category_name': 'Business and Pages',
          'key_last4': '9f2c',
          'keys': [
            {'last4': '9f2c', 'created': '2026-12-28 10:24:30'},
          ],
          'shared_with': [
            {'user_id': 1, 'user_name': 'mahmoudali', 'user_fullname': 'Mahmoud Ali'},
          ],
        });
      }
      return ok(const []);
    };
    await shot(t, '/downloads/developer_key_once.png',
        const DeveloperAppScreen(id: '7'),
        tapKey: 'developer_new_key');
    /* the confirm dialog has to be answered before the key is minted */
    await t.tap(find.text(tr('Make a new key')));
    for (var i = 0; i < 10; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await t.pump(const Duration(milliseconds: 40));
    }
    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('/downloads/developer_key_once.png').writeAsBytes(bytes!.buffer.asUint8List());
    });
  });
}
