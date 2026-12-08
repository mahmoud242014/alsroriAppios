import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/providers/system_provider.dart';
import 'package:alsrori_app/screens/sign_in/sign_in_screen.dart';
import 'package:alsrori_app/widgets/brand_logo.dart';

/// The sign-in page carries the app's own wordmark, the one the feed header, splash and loading
/// screen draw, which is generated from the site's logo file. Not a new asset.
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
    final mi =
        '${Platform.environment['HOME']}/alsrori/flutter335/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf';
    await (FontLoader('MaterialIcons')..addFont(File(mi).readAsBytes().then(tj))).load();
  });

  testWidgets('the sign-in page shows the app wordmark above the title', (t) async {
    t.view.physicalSize = const Size(360, 800);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
      overrides: [systemProvider.overrideWithValue(<String, dynamic>{})],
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
            home: const SignInScreen(),
          ),
        ),
      ),
    ));
    for (var i = 0; i < 20; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump(const Duration(milliseconds: 50));
    }

    expect(find.byType(BrandLogo), findsOneWidget);
    /* the shared widget and the shared asset, not a copy made for this screen */
    expect(BrandLogo.assetPath, 'assets/images/brand/alsrori_logo.png');
    final logo = t.getTopLeft(find.byType(BrandLogo));
    final title = t.getTopLeft(find.text(tr('Sign In to your Account')));
    expect(logo.dy, lessThan(title.dy), reason: 'the wordmark sits above the title');

    await expectLater(find.byType(MaterialApp),
        matchesGoldenFile('goldens/m71u_signin_logo_360.png'));
  });
}
