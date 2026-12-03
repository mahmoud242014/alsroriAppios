import 'dart:convert';
import 'dart:io';
import 'package:alsrori_app/screens/feed/money_gifts.dart' show moneyStatusFetcher;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/screens/feed/ad_campaign_screens.dart' show setWalletCaps;
import 'package:easy_localization/easy_localization.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:alsrori_app/screens/feed/ad_campaign_screens.dart';
import 'package:alsrori_app/screens/feed/explore_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const walletData = {'wallet_enabled': true, 'points_enabled': true, 'balance_formatted': 'ج933.50', 'transactions': [{'node_type': 'tip', 'amount': '10', 'amount_formatted': 'ج10.00', 'type': 'out', 'date': '2026-10-25 10:56:27'}, {'node_type': 'recharge', 'amount': '250', 'amount_formatted': 'ج250.00', 'type': 'in', 'date': '2026-10-20 09:00:00'}], 'points': 120, 'points_log': [{'node_type': 'post', 'points': '5', 'time': '2026-10-21 08:00:00'}]};
const settings = {
  'account': {'user_name': 'sara.ali', 'user_firstname': 'سارة', 'user_lastname': 'علي', 'user_email_verified': true, 'user_phone_verified': false},
  'privacy': {'user_privacy_chat': 'friends', 'user_privacy_wall': 'me', 'user_privacy_photos': 'public', 'user_privacy_friends': 'public'},
  'privacy_toggles': {'user_chat_enabled': true, 'user_incognito_enabled': false},
  'notifications': {'email_post_likes': true, 'email_post_comments': false, 'chat_sound': true},
  'security': {'two_factor_enabled': false},
};
const campaigns = {
  'wallet_balance_formatted': 'ج933.50',
  'campaigns': [
    {'campaign_id': '11', 'campaign_title': 'عرض خاص على جميع المنتجات هذا الأسبوع بخصم كبير جداً', 'campaign_start_date': '2026-11-01', 'campaign_end_date': '2026-12-01', 'campaign_budget': '5.00', 'campaign_spend': '0.45', 'campaign_budget_formatted': 'ج5.00', 'campaign_spend_formatted': 'ج0.45', 'campaign_views': '0', 'campaign_clicks': '9', 'status': 'active'},
    {'campaign_id': '12', 'campaign_title': 'Winter sale', 'campaign_start_date': '2026-10-01', 'campaign_end_date': '2026-10-20', 'campaign_budget': '10.00', 'campaign_spend': '10.00', 'campaign_views': '1200', 'campaign_clicks': '40', 'status': 'ended'},
  ],
};

/// easy_localization's RootBundleAssetLoader only completes for the first
/// EasyLocalization instance in a test process; later instances never render.
/// Same JSON read from disk (see points_render_test.dart).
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
  setUp(() {
    setWalletCaps({'ads_write': true, 'transfer': true, 'convert': true});
    moneyStatusFetcher = (path) async => {'statusCode': 200, 'body': {'data': {'ads_app_enabled': 1, 'transfers_app_enabled': 1}}};
  });
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized();
    await EasyLocalization.ensureInitialized();
    ByteData tj(List<int> b) => ByteData.sublistView(Uint8List.fromList(b));
    await (FontLoader('Tajawal')
          ..addFont(File('assets/fonts/Tajawal/Tajawal-Regular.ttf').readAsBytes().then(tj))
          ..addFont(File('assets/fonts/Tajawal/Tajawal-Bold.ttf').readAsBytes().then(tj)))
        .load();
    final mi = '${Platform.environment['HOME']}/alsrori/flutter335/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf';
    await (FontLoader('MaterialIcons')..addFont(File(mi).readAsBytes().then(tj))).load();
  });

  testWidgets('ad form review and wallet, Arabic 320 px, dark', (t) async {
    t.view.physicalSize = const Size(960, 2000);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    Widget app(Widget home, bool dark) => ProviderScope(overrides: [walletProvider.overrideWith((ref) async => walletData)], child: EasyLocalization(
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
                    theme: ThemeData(fontFamily: 'Tajawal', useMaterial3: true, colorSchemeSeed: Colors.indigo),
                    darkTheme: ThemeData(brightness: Brightness.dark, fontFamily: 'Tajawal', useMaterial3: true, colorSchemeSeed: Colors.indigo),
                    themeMode: dark ? ThemeMode.dark : ThemeMode.light,
                    debugShowCheckedModeBanner: false,
                    home: home,
                  )),
        ));
    Future<void> pumpAll() async {
      for (var k = 0; k < 100 && find.byType(Scaffold).evaluate().isEmpty; k++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        await t.pump(const Duration(milliseconds: 50));
      }
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 200)));
      for (var i = 0; i < 5; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    const info = {'wallet_balance_formatted': 'ج933.50', 'cost_per_click_formatted': 'ج0.05', 'cost_per_view_formatted': 'ج0.01', 'approval_required': true};
    await t.pumpWidget(app(const CampaignFormScreen(info: info), true));
    await pumpAll();
    await t.enterText(find.byKey(const ValueKey('ad-title')), 'عرض الشتاء');
    await t.enterText(find.byKey(const ValueKey('ad-budget')), '100');
    await t.enterText(find.byKey(const ValueKey('ad-url')), 'https://example.com');
    await t.enterText(find.byKey(const ValueKey('ad-ads_title')), 'خصم كبير');
    await pumpAll();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/ad_form_ar_320_dark.png'));
    for (final k in ['ad-start', 'ad-end']) {
      await t.scrollUntilVisible(find.byKey(ValueKey(k)), -200, scrollable: find.byType(Scrollable).first);
      await t.tap(find.byKey(ValueKey(k)));
      await pumpAll();
      await t.tap(find.descendant(of: find.byType(Dialog), matching: find.byType(TextButton)).last);
      await pumpAll();
    }
    // the form now requires an image for non-post ads: the FX_COVER hook sets it on tap
    await t.scrollUntilVisible(find.byKey(const ValueKey('ad-image')), -200, scrollable: find.byType(Scrollable).first);
    await t.tap(find.byKey(const ValueKey('ad-image')));
    await pumpAll();
    await t.scrollUntilVisible(find.byKey(const ValueKey('ad-submit')), 300, scrollable: find.byType(Scrollable).first);
    await t.tap(find.byKey(const ValueKey('ad-submit')));
    await pumpAll();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/ad_confirm_ar_320_dark.png'));
    await t.tap(find.byKey(const ValueKey('ad-confirm-yes')));
    await pumpAll();
    await t.pumpWidget(app(const Scaffold(body: WalletTab()), true));
    await pumpAll();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/wallet_ar_320_dark.png'));
  });
}
