import 'support/material_font.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/providers/system_provider.dart';
import 'package:alsrori_app/screens/sign_in/sign_in_screen.dart';
import 'package:alsrori_app/widgets/google_sign_in_button.dart';

/// The Google door is drawn on the sign-in page only when the site has it switched on and the
/// build carries a client ID. This renders the page with both true, so a missing button is caught
/// here instead of on a phone. Run with the real client ID:
///   flutter test --no-pub --dart-define=GOOGLE_WEB_CLIENT_ID=<web client id> \
///     test/google_button_visible_test.dart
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

  testWidgets('the sign-in page draws the Google door when the site has it on', (t) async {
    t.view.physicalSize = const Size(360, 800);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
      overrides: [
        systemProvider.overrideWithValue(<String, dynamic>{'google_login_enabled': '1'}),
      ],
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
            home: const RepaintBoundary(
                key: ValueKey('frame'), child: SignInScreen()),
          ),
        ),
      ),
    ));
    for (var i = 0; i < 20; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump(const Duration(milliseconds: 50));
    }

    /* the button only exists when the build carries the web client ID, so this file is run with
       the real define; without it the assertion below is the failure, not a skip */
    expect(find.byType(GoogleSignInButton), findsOneWidget);
    expect(find.byKey(const Key('google_sign_in')), findsOneWidget);
    expect(find.text('المتابعة بحساب Google'), findsOneWidget);

    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('/downloads/signin_google.png').writeAsBytes(bytes!.buffer.asUint8List());
    });
  });
}
