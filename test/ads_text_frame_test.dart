import 'dart:io';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/common/themes.dart';
import 'package:alsrori_app/screens/ads/ads_campaigns_screen.dart';
import 'package:alsrori_app/screens/ads/ads_dashboard_screen.dart';
import 'package:alsrori_app/screens/ads/ads_wallet_screen.dart';
import 'package:alsrori_app/utilities/ads_api.dart';
import 'package:alsrori_app/utilities/functions.dart';

import 'support/app_fonts.dart';

/// The ad screens with the exact strings the owner photographed: the site wraps a number in
/// `<span dir="ltr">` and sends the currency on its own, and the app used to draw that markup.
void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIconFont();
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
  });

  /* the site's own shape, as the owner photographed it: the symbol and the amount in one string */
  const balance = 'م.ج <span dir="ltr">988,655.00</span>';
  final pricingData = <String, dynamic>{
    'wallet_balance': balance,
    'wallet_enabled': true,
    'approval_required': true,
    'hold_enabled': true,
    'pricing': <String, dynamic>{
      'currency_symbol': 'م.ج',
      'wallet_balance': balance,
      'min_budget': 'م.ج <span dir="ltr">50.00</span>',
      'per_click': 'م.ج <span dir="ltr">1.00</span>',
      'per_view': 'م.ج <span dir="ltr">0.75</span>',
      'cpm_click': 'م.ج <span dir="ltr">10.00</span>',
      'cpm_view': 'م.ج <span dir="ltr">5.00</span>',
    },
  };

  final campaignsData = <String, dynamic>{
    ...pricingData,
    'campaigns': [
      {
        'campaign_id': 53,
        'title': 'حملة المطعم &hearts;',
        'status': 'active',
        'budget': '<span dir="ltr">1,000.00</span>',
        'budget_formatted': 'ج.م <span dir="ltr">1,000.00</span>',
        'spend': '<span dir="ltr">1.00</span>',
        'spend_formatted': '<span dir="ltr">1.00</span>',
        'daily_limit': '<span dir="ltr">999.00</span>',
        'today_spend': '<span dir="ltr">999.00</span>',
        'remaining': '<span dir="ltr">1</span>',
        'views': '12',
        'clicks': '3',
      },
    ],
  };

  final dashboardData = <String, dynamic>{
    ...pricingData,
    'dashboard': {
      'currency_symbol': 'م.ج',
      'today': {'spend': '<span dir="ltr">999.00</span>', 'impressions': '4', 'clicks': '1'},
      'yesterday': {'spend': '<span dir="ltr">12.00</span>', 'impressions': '2', 'clicks': '0'},
      'best': {'title': '&amp;hearts;', 'units': '3', 'spend': '<span dir="ltr">1.00</span>'},
      'campaigns': <dynamic>[],
      'series': <dynamic>[],
      'data_days': 1,
      'window_days': 30,
    },
  };

  testWidgets('the ad screens draw the site\'s text as text', (t) async {
    final which = ValueNotifier<int>(0);
    /* the site's answer shape: statusCode 200 with the payload under `data` */
    adsGet = (path, query) async {
      final data = path.contains('dashboard')
          ? dashboardData
          : path.contains('campaigns')
              ? campaignsData
              : pricingData;
      return {'statusCode': 200, 'body': {'status': 'success', 'data': data}};
    };
    t.view.devicePixelRatio = 3.0;
    addTearDown(t.view.reset);
    final pricing = AdsPricing.from(pricingData);
    /* the runes behind the box in the campaign title, so the box is explained, not assumed */
    final title = cleanServerText('حملة المطعم &hearts;');
    // ignore: avoid_print
    print('TITLE RUNES: ${title.runes.map((r) => r.toRadixString(16)).join(' ')}');

    await t.pumpWidget(EasyLocalization(
      supportedLocales: const [Locale('ar', 'SA')],
      path: 'assets/translations',
      fallbackLocale: const Locale('ar', 'SA'),
      startLocale: const Locale('ar', 'SA'),
      child: Builder(builder: (context) {
        /* the theme carries the Arabic font from the context, or the text draws as empty boxes */
        final theme = appTheme(isDark: true, context: context);
        return RepaintBoundary(
          key: const ValueKey('frame'),
          child: MaterialApp(
            theme: theme,
            locale: const Locale('ar', 'SA'),
            localizationsDelegates: context.localizationDelegates,
            supportedLocales: context.supportedLocales,
            home: Directionality(
              textDirection: ui.TextDirection.rtl,
              /* the campaign screen reads the identity provider for its acting-page line */
              child: ProviderScope(child: ValueListenableBuilder<int>(
                valueListenable: which,
                builder: (_, index, __) => switch (index) {
                  0 => AdsWalletScreen(pricing: pricing),
                  1 => const AdsCampaignsScreen(),
                  _ => const AdsDashboardScreen(),
                },
              )),
            ),
          ),
        );
      }),
    ));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 400)));

    Future<void> shoot(String file, Size size) async {
      t.view.physicalSize = size * 3;
      await t.pump();
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 120));
      }
      final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
      await t.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 2.0);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        await File(file).writeAsBytes(bytes!.buffer.asUint8List());
      });
    }

    /* nothing on the screen may show markup, whatever the site sent */
    void noMarkup() {
      for (final w in t.widgetList<Text>(find.byType(Text))) {
        final s = w.data ?? '';
        expect(s.contains('<'), isFalse, reason: 'raw markup drawn: $s');
        expect(s.contains('&lt;'), isFalse, reason: 'escaped markup drawn: $s');
      }
    }

    await shoot('/downloads/ads_wallet_320.png', const Size(320, 640));
    noMarkup();
    await shoot('/downloads/ads_wallet_360.png', const Size(360, 720));

    which.value = 1;
    await t.pump();
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 400)));
    await shoot('/downloads/ads_campaigns_360.png', const Size(360, 720));
    noMarkup();

    which.value = 2;
    await t.pump();
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 400)));
    await shoot('/downloads/ads_dashboard_360.png', const Size(360, 720));
    noMarkup();
  });
}
