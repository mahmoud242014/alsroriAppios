import 'dart:io';
import 'package:flutter/material.dart';
import 'package:alsrori_app/screens/feed/money_gifts.dart' show moneyStatusFetcher;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/screens/feed/ad_campaign_screens.dart' show setWalletCaps;
import 'package:easy_localization/easy_localization.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:alsrori_app/screens/feed/account_overview_screens.dart';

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
    {'campaign_id': '11', 'campaign_title': 'عرض خاص على جميع المنتجات هذا الأسبوع بخصم كبير جداً', 'campaign_start_date': '2026-11-01', 'campaign_end_date': '2026-12-01', 'campaign_budget': '5.00', 'campaign_spend': '0.45', 'campaign_budget_formatted': 'ج5.00', 'campaign_spend_formatted': 'ج0.45', 'campaign_views': '0', 'campaign_clicks': '9', 'ads_type': 'url', 'status': 'active'},
    {'campaign_id': '12', 'campaign_title': 'Winter sale', 'campaign_start_date': '2026-10-01', 'campaign_end_date': '2026-10-20', 'campaign_budget': '10.00', 'campaign_spend': '10.00', 'campaign_views': '1200', 'campaign_clicks': '40', 'status': 'ended'},
  ],
};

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

  testWidgets('read-only settings and campaigns, Arabic 320 px, light and dark', (t) async {
    t.view.physicalSize = const Size(960, 2000);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    Widget app(Widget home, bool dark) => EasyLocalization(
          supportedLocales: const [Locale('ar', 'SA')],
          path: 'assets/translations',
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
        );
    Future<void> pumpAll() async {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 200)));
      for (var i = 0; i < 5; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    await t.pumpWidget(app(MySettingsScreen(loader: () async => settings), false));
    await pumpAll();
    expect(find.byKey(const ValueKey('read-only-note')), findsOneWidget);
    expect(find.text('سارة علي'), findsOneWidget);
    expect(find.text('الأصدقاء'), findsOneWidget); // privacy chat = friends
    expect(find.byType(Switch), findsNothing); // nothing editable-looking
    expect(find.byType(Checkbox), findsNothing);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/my_settings_ar_320_light.png'));

    await t.pumpWidget(app(MyCampaignsScreen(loader: () async => campaigns), true));
    await pumpAll();
    expect(find.byKey(const ValueKey('campaign-11')), findsOneWidget);
    expect(find.text('نشطة'), findsOneWidget);
    expect(find.text('منتهية'), findsOneWidget);
    expect(find.byType(Switch), findsNothing);

    expect(find.text('ج5.00'), findsOneWidget); // money shown only with the site's own currency formatting
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/my_campaigns_ar_320_dark.png'));

    await t.pumpWidget(app(MyCampaignsScreen(loader: () async => {'_unavailable': 403}), false));
    await pumpAll();
    expect(find.byKey(const ValueKey('unavailable')), findsOneWidget);
    // 403 = explicit refusal; 400/404 (malformed / missing route) must stay a plain load error
    expect(find.text('غير متاح حالياً'), findsOneWidget);
    for (final code in [400, 404]) {
      await t.pumpWidget(app(MyCampaignsScreen(loader: () async => null), false));
      await pumpAll();
      expect(find.byKey(const ValueKey('unavailable')), findsNothing, reason: 'HTTP $code is not a permission answer');
      expect(find.text('تعذر التحميل. حاول لاحقاً.'), findsOneWidget);
    }
    // load failure and empty list
    await t.pumpWidget(app(MyCampaignsScreen(loader: () async => null), false));
    await pumpAll();
    expect(find.text('تعذر التحميل. حاول لاحقاً.'), findsOneWidget);
    await t.pumpWidget(app(MyCampaignsScreen(loader: () async => {'campaigns': []}), false));
    await pumpAll();
    expect(find.text('لا توجد حملات بعد'), findsOneWidget);
  });
}
