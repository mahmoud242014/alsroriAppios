import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/screens/settings/account_details_screen.dart';

import 'support/app_fonts.dart';

/// The account settings screen as the phone draws it, with the real account's own values.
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

  testWidgets('the account settings frame', (t) async {
    t.view.physicalSize = const Size(412 * 3, 892 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);

    accountDetailsRequest = () async => {
          'statusCode': 200,
          'body': {
            'status': 'success',
            'data': {
              'firstname': 'Play',
              'lastname': 'Review',
              'username': 'playreview',
              'name_editable': true,
              'username_editable': true,
              'name_min_length': 3,
              'name_max_length': 50,
              'verified_badge_resets_on_change': false,
              'email': 'playreview@alsrori.com',
              'email_verified': false,
              'phone': '+201000000000',
              'phone_country_code': '+20',
              'phone_hint': 'رقم الهاتف (مثال: 01012345678) - مطلوب لحسابك',
            }
          }
        };
    accountSaveRequest = (b) async => {'statusCode': 200, 'body': {'status': 'success'}};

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
              child: AccountDetailsScreen(onVerifiedTap: () {}),
            ),
          ),
        );
      }),
    ));
    for (var i = 0; i < 30 && find.byKey(const Key('account_first')).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 20)));
      await t.pump(const Duration(milliseconds: 40));
    }
    await t.pump(const Duration(milliseconds: 100));

    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('/downloads/account_settings.png').writeAsBytes(bytes!.buffer.asUint8List());
    });
  });

  testWidgets('the account settings frame after the site refuses for a missing country', (t) async {
    t.view.physicalSize = const Size(412 * 3, 892 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);

    accountDetailsRequest = () async => {
          'statusCode': 200,
          'body': {
            'status': 'success',
            'data': {
              'firstname': 'Play',
              'lastname': 'Review',
              'username': 'playreview',
              'name_editable': true,
              'username_editable': true,
              'name_min_length': 3,
              'name_max_length': 50,
              'verified_badge_resets_on_change': false,
              'email': 'playreview@alsrori.com',
              'phone': '+201000000000',
              'phone_hint': 'رقم الهاتف (مثال: 01012345678) - مطلوب لحسابك',
            }
          }
        };
    accountSaveRequest = (b) async => {
          'statusCode': 400,
          'body': {'status': 'error', 'message': 'حدد بلد صالح'},
        };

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
              child: AccountDetailsScreen(onVerifiedTap: () {}),
            ),
          ),
        );
      }),
    ));
    for (var i = 0; i < 30 && find.byKey(const Key('account_first')).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 20)));
      await t.pump(const Duration(milliseconds: 40));
    }
    await t.enterText(find.byKey(const Key('account_password')), 'secret123');
    await t.tap(find.byKey(const Key('account_save')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('حدد بلد صالح'), findsOneWidget);

    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('/downloads/account_settings_country_missing.png')
          .writeAsBytes(bytes!.buffer.asUint8List());
    });
  });
}
