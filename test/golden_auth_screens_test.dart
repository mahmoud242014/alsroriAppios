import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/providers/system_provider.dart';
import 'package:alsrori_app/screens/sign_in/sign_in_screen.dart';
import 'package:alsrori_app/screens/sign_up/sign_up_screen.dart';
import 'package:alsrori_app/utilities/country_detect.dart';
import 'package:alsrori_app/utilities/username_check.dart';

/// The two screens a person meets before they are inside the app, at both phone widths, in Arabic.
/// Rendered before the redesign and after it, so the change is visible rather than claimed.
class _DiskAssetLoader extends AssetLoader {
  const _DiskAssetLoader();

  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async {
    final code = (locale.countryCode == null || locale.countryCode!.isEmpty)
        ? locale.languageCode
        : '${locale.languageCode}-${locale.countryCode}';
    final raw = await File('$path/$code.json').readAsString();
    return Map<String, dynamic>.from(jsonDecode(raw) as Map);
  }
}

/// Answers every request with an empty success, so the page renders as it does on a device with a
/// working network instead of with error banners, and a failed fetch leaves no retry behind.
class _QuietClient extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    const body = '{"status":"success","data":[]}';
    return http.StreamedResponse(Stream.value(utf8.encode(body)), 200,
        headers: const {'content-type': 'application/json'});
  }
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized();
    await EasyLocalization.ensureInitialized();
    ByteData bd(List<int> b) => ByteData.sublistView(Uint8List.fromList(b));
    await (FontLoader('Tajawal')
          ..addFont(File('assets/fonts/Tajawal/Tajawal-Regular.ttf').readAsBytes().then(bd))
          ..addFont(File('assets/fonts/Tajawal/Tajawal-Bold.ttf').readAsBytes().then(bd)))
        .load();
    await (FontLoader('Roboto')
          ..addFont(File('assets/fonts/Tajawal/Tajawal-Regular.ttf').readAsBytes().then(bd))
          ..addFont(File('assets/fonts/Tajawal/Tajawal-Bold.ttf').readAsBytes().then(bd)))
        .load();
    final mi =
        '${Platform.environment['HOME']}/alsrori/flutter335/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf';
    await (FontLoader('MaterialIcons')..addFont(File(mi).readAsBytes().then(bd))).load();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.path,
    );
    /* the username check is a seam: a real one answers 400 in a test, starts a rate-limit
       backoff, and leaves its timer behind after the tree is gone */
    usernameCheck = (name) async => const UsernameCheckResult(UsernameVerdict.available);
    /* the phone's own timezone is how the sign-up screen picks the dial code: without this the
       test renderer says UTC and the golden shows +1, which no Egyptian phone ever shows */
    debugSetLocalTimeZone('Africa/Cairo');
  });

  /* the flags a real device sees: registration open, social login on with the three the site
     offers. An empty map draws a page with no social buttons and no way to sign up, which is not
     the screen anyone meets. */
  final system = <String, dynamic>{
    'registration_enabled': true,
    'social_login_enabled': true,
    'facebook_login_enabled': true,
    'google_login_enabled': true,
    'twitter_login_enabled': true,
    'show_usernames_enabled': true,
  };

  Widget wrap(Widget home) => ProviderScope(
        overrides: [systemProvider.overrideWithValue(system)],
        child: EasyLocalization(
          supportedLocales: const [Locale('ar', 'SA')],
          path: 'assets/translations',
          assetLoader: const _DiskAssetLoader(),
          fallbackLocale: const Locale('ar', 'SA'),
          startLocale: const Locale('ar', 'SA'),
          child: Builder(
            builder: (context) => MaterialApp(
              locale: context.locale,
              supportedLocales: context.supportedLocales,
              localizationsDelegates: context.localizationDelegates,
              theme: ThemeData(
                  brightness: Brightness.dark,
                  fontFamily: 'Tajawal',
                  useMaterial3: true,
                  colorSchemeSeed: Colors.indigo),
              debugShowCheckedModeBanner: false,
              home: home,
            ),
          ),
        ),
      );

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 20; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> render(WidgetTester t, Widget home, String golden) async {
    await http.runWithClient(() async {
      await t.pumpWidget(wrap(home));
      await settle(t);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile(golden));
      /* the suggestion debounce and the scroll fade are real timers; let them fire before the
         tree goes away */
      await t.pump(const Duration(seconds: 1));
      await t.pumpWidget(const SizedBox());
      /* a failed fetch leaves a retry behind; run the clock far enough for any of them to fire */
      await t.pump(const Duration(seconds: 40));
    }, () => _QuietClient());
  }

  for (final size in const [Size(360, 900), Size(412, 900)]) {
    final w = size.width.toInt();

    testWidgets('sign in at $w wide, Arabic', (t) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1.0;
      addTearDown(t.view.reset);
      await render(t, const SignInScreen(), 'goldens/auth_signin_$w.png');
    });

    testWidgets('sign up at $w wide, Arabic', (t) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1.0;
      addTearDown(t.view.reset);
      await render(t, const SignUpScreen(), 'goldens/auth_signup_$w.png');
    });
  }
}
