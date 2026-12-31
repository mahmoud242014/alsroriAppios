import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/common/themes.dart';
import 'package:alsrori_app/screens/feed/account_overview_screens.dart' show loadSettings;
import 'package:alsrori_app/screens/settings/account_security_screen.dart';
import 'package:alsrori_app/screens/settings/sessions_screen.dart';
import 'package:alsrori_app/screens/settings/verification_screen.dart';

import 'support/app_fonts.dart';

/// Verification, account security and sessions, drawn from the answer the site gave for account 227
/// on 31/12 — not from a made-up shape. Before: the 404 path that said the feature lives on the
/// site. After: the same screens with the site's own data.
void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIconFont();
  });

  Map<String, dynamic> real(String file) =>
      Map<String, dynamic>.from(jsonDecode(File('/downloads/$file').readAsStringSync()) as Map);

  Future<void> shot(WidgetTester t, Widget screen, String path) async {
    t.view.physicalSize = const Size(1170, 1400);
    t.view.devicePixelRatio = 3.0;
    addTearDown(t.view.reset);
    await t.pumpWidget(EasyLocalization(
      supportedLocales: const [Locale('ar', 'SA')],
      path: 'assets/translations',
      fallbackLocale: const Locale('ar', 'SA'),
      startLocale: const Locale('ar', 'SA'),
      child: Builder(builder: (context) {
        return RepaintBoundary(
          key: const ValueKey('frame'),
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: appTheme(context: context, isDark: false),
            locale: const Locale('ar', 'SA'),
            localizationsDelegates: context.localizationDelegates,
            supportedLocales: context.supportedLocales,
            home: Directionality(
              textDirection: ui.TextDirection.rtl,
              child: screen,
            ),
          ),
        );
      }),
    ));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 80));
    }
    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File(path).writeAsBytes(bytes!.buffer.asUint8List());
    });
  }

  testWidgets('account security, sessions and verification load in the app', (t) async {
    final account = real('real_account.json');
    final sessions = real('real_sessions.json');
    final verification = real('real_verification.json');
    accountReader = () async =>
        Map<String, dynamic>.from((account['body'] as Map)['data'] as Map);
    sessionsApi = (endpoint, {method = 'GET', body}) async => sessions;
    verificationApi = (endpoint, {method = 'GET', body, query}) async => verification;
    addTearDown(() {
      accountReader = loadSettings;
      sessionsApi = (endpoint, {method = 'GET', body}) async =>
          {'statusCode': 404, 'body': <String, dynamic>{}};
      verificationApi = (endpoint, {method = 'GET', body, query}) async =>
          {'statusCode': 404, 'body': <String, dynamic>{}};
    });

    await shot(t, const AccountSecurityScreen(), '/downloads/security_live_light.png');
    expect(find.text('اسم المستخدم'), findsWidgets,
        reason: 'the account form the site answered for is on screen');
    expect(find.textContaining('الهاتف'), findsWidgets,
        reason: 'the rows the site answered for are drawn');
    await shot(t, const SessionsScreen(), '/downloads/sessions_live_light.png');
    await shot(t, const VerificationScreen(), '/downloads/verification_live_light.png');
  });
}
