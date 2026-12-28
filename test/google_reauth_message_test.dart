import 'support/material_font.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:google_sign_in/google_sign_in.dart';

import 'package:alsrori_app/utilities/google_auth.dart';

/// The sentence a person sees when Play Services answers "Account reauth failed".
///
/// It has to name the step that fixes it (the phone's own Google account) instead of saying the
/// sign-in was cancelled, and it has to be the Arabic the app ships, not a raw key. This renders it
/// at the width of the sign-in page's red bar and saves the frame, so the wording, the RTL run and
/// the length are checked as pixels and not only as strings.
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

const String _key =
    'Google needs you to sign in to your account on this phone again. Open the phone settings, Accounts, Google, remove the account and add it back, then try once more. You can sign in with your password meanwhile.';

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized();
    await EasyLocalization.ensureInitialized();
    ByteData tj(List<int> b) => ByteData.sublistView(Uint8List.fromList(b));
    await (FontLoader('Tajawal')
          ..addFont(File('assets/fonts/Tajawal/Tajawal-Regular.ttf').readAsBytes().then(tj))
          ..addFont(File('assets/fonts/Tajawal/Tajawal-Bold.ttf').readAsBytes().then(tj)))
        .load();
    final mi = materialIconsFontPath();
    await (FontLoader('MaterialIcons')..addFont(File(mi).readAsBytes().then(tj))).load();
  });

  test('the plugin\'s reauth answer is its own problem', () {
    final outcome = googleProblemFromException(const GoogleSignInException(
      code: GoogleSignInExceptionCode.canceled,
      description: 'Account reauth failed. [16]',
    ));
    expect(outcome.problem, GoogleSignInProblem.reauthRequired);
  });

  testWidgets('the reauth sentence is the Arabic line, rendered', (t) async {
    t.view.physicalSize = const Size(360, 800);
    t.view.devicePixelRatio = 2.0;
    addTearDown(t.view.reset);
    await t.pumpWidget(EasyLocalization(
      supportedLocales: const [Locale('ar', 'SA'), Locale('en', 'US')],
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
          home: Scaffold(
            body: Center(
              child: RepaintBoundary(
                key: const ValueKey('frame'),
                child: Container(
                  width: 320,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  decoration: BoxDecoration(
                      color: const Color(0xFFE53935),
                      borderRadius: BorderRadius.circular(18)),
                  child: Text(tr(_key),
                      key: const Key('reauth_message'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white, fontSize: 13, height: 1.4)),
                ),
              ),
            ),
          ),
        ),
      ),
    ));
    for (var i = 0; i < 20; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump(const Duration(milliseconds: 50));
    }

    final texts = t.widgetList<Text>(find.byType(Text)).map((w) => w.data ?? '').toList();
        final shown = t.widget<Text>(find.byKey(const Key('reauth_message'))).data!;
    expect(shown, isNot(_key), reason: 'the raw key would mean the Arabic is missing');
    expect(shown.contains('ثم الحسابات'), isTrue, reason: 'it names the step: phone settings, Accounts');

    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('/downloads/google_reauth_message.png').writeAsBytes(bytes!.buffer.asUint8List());
    });
  });
}
