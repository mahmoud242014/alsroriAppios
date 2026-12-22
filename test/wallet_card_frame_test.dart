import 'dart:io';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/feed/ad_campaign_screens.dart' show setWalletCaps;
import 'package:alsrori_app/screens/feed/explore_screen.dart';
import 'package:alsrori_app/screens/feed/money_gifts.dart' show moneyStatusFetcher;

import 'support/app_fonts.dart';

/// The wallet card at phone width, with numbers big enough to find the squeeze.
///
/// A six-figure balance, a large single transaction and a second currency are what push an Arabic
/// row into wrapping; a two-digit balance hides the same defect.
Future<void> _frame(WidgetTester t, String path) async {
  final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
  await t.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2.0);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    await File(path).writeAsBytes(bytes!.buffer.asUint8List());
  });
  await t.pump(const Duration(seconds: 1));
}

void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIconFont();
  });

  setUp(() {
    setWalletCaps({'ads_write': true, 'transfer': true, 'convert': true});
    moneyStatusFetcher = (path) async => {
          'statusCode': 200,
          'body': {
            'data': {'ads_app_enabled': 1, 'transfers_app_enabled': 1}
          }
        };
  });

  testWidgets('the wallet card at 390, with real numbers', (t) async {
    t.view.physicalSize = const Size(1170, 2532);
    t.view.devicePixelRatio = 3.0;
    addTearDown(t.view.reset);

    await t.pumpWidget(ProviderScope(
      overrides: [
        walletProvider.overrideWith((ref) async => {
              'wallet_enabled': true,
              'points_enabled': true,
              'balance_formatted': '482,350.00 ج.م',
              'transactions': [
                {'node_type': 'transfer', 'amount': '125,000.00', 'type': 'out', 'date': '2026-12-20'},
                {'node_type': 'recharge', 'amount': '10.00', 'type': 'in', 'date': '2026-12-18'},
              ],
              'points': 12480,
              'points_log': [],
              'recharge': {'bank_enabled': true, 'bank': {'name': 'بنك مصر', 'account_name': 'محمود علي'}},
            })
      ],
      child: EasyLocalization(
        supportedLocales: const [Locale('ar', 'SA')],
        path: 'assets/translations',
        fallbackLocale: const Locale('ar', 'SA'),
        startLocale: const Locale('ar', 'SA'),
        child: Builder(builder: (context) {
          return MaterialApp(
            theme: ThemeData.dark(),
            locale: const Locale('ar', 'SA'),
            localizationsDelegates: context.localizationDelegates,
            supportedLocales: context.supportedLocales,
            home: const Directionality(
              textDirection: ui.TextDirection.rtl,
              child: RepaintBoundary(
                key: ValueKey('frame'),
                child: Scaffold(body: WalletTab()),
              ),
            ),
          );
        }),
      ),
    ));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 400)));
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }
    expect(find.byType(Card), findsWidgets);
    await _frame(t, '/downloads/wallet_card_390.png');
  });
}
