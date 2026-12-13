import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/common/themes.dart';
import 'package:alsrori_app/screens/feed/ad_campaign_screens.dart' show setWalletCaps;
import 'package:alsrori_app/screens/feed/wallet_overview.dart';
import 'package:alsrori_app/utilities/play_billing_setup.dart';

/// The wallet's services list on Android, where the way to buy balance is Play and nothing else.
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
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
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
  });

  testWidgets('the wallet services list on Android, in Arabic at 412 wide', (tester) async {
    await EasyLocalization.ensureInitialized();
    playBillingAvailable = () => true;
    addTearDown(() => playBillingAvailable = () => false);
    /* the capabilities the site sends with the wallet: with them open, every service is drawn */
    setWalletCaps(const {'topup_bank': true, 'withdraw': true, 'pin_reset': true});
    addTearDown(() => setWalletCaps(null));
    tester.view.physicalSize = const Size(412, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final data = <String, dynamic>{
      'balance': 1250,
      'balance_formatted': '1,250.00 EGP',
      'pin_set': true,
      'withdraw': {'enabled': true, 'min_formatted': '50.00 EGP', 'enabled_flag': 1},
      'transfer': {'max_formatted': '1000.00 EGP'},
      'recharge': {'bank_enabled': true},
    };

    await tester.runAsync(() async {
      await tester.pumpWidget(EasyLocalization(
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
            /* the app's own theme, not a look-alike: a golden is only worth reading if it is the
               screen a person meets */
            theme: appTheme(isDark: true, context: context),
            debugShowCheckedModeBanner: false,
            home: Builder(
              builder: (inner) => Scaffold(
                backgroundColor: Theme.of(inner).colorScheme.surface,
                body: SingleChildScrollView(child: WalletOverview(data: data)),
              ),
            ),
          ),
        ),
      ));
      await Future<void>.delayed(const Duration(milliseconds: 400));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    await expectLater(find.byType(Scaffold),
        matchesGoldenFile('goldens/wallet_services_android_ar_412.png'));
  });

  testWidgets('the same list with the site\'s capabilities closed: no apology rows', (tester) async {
    await EasyLocalization.ensureInitialized();
    playBillingAvailable = () => true;
    addTearDown(() => playBillingAvailable = () => false);
    /* no capabilities known is how capBlocked reads "closed" */
    setWalletCaps(null);
    tester.view.physicalSize = const Size(412, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final data = <String, dynamic>{
      'balance': 1250,
      'balance_formatted': '1,250.00 EGP',
      'pin_set': true,
      'withdraw': {'enabled': true, 'min_formatted': '50.00 EGP'},
      'transfer': {'max_formatted': '1000.00 EGP'},
      'recharge': {'bank_enabled': true},
    };

    await tester.runAsync(() async {
      await tester.pumpWidget(EasyLocalization(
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
            theme: appTheme(isDark: true, context: context),
            debugShowCheckedModeBanner: false,
            home: Builder(
              builder: (inner) => Scaffold(
                backgroundColor: Theme.of(inner).colorScheme.surface,
                body: SingleChildScrollView(child: WalletOverview(data: data)),
              ),
            ),
          ),
        ),
      ));
      await Future<void>.delayed(const Duration(milliseconds: 400));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    await expectLater(find.byType(Scaffold),
        matchesGoldenFile('goldens/wallet_services_gate_closed_ar_412.png'));
  });
}
