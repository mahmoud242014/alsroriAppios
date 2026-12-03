import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:alsrori_app/screens/feed/money_gifts.dart' show moneyStatusFetcher;
import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/screens/feed/ad_campaign_screens.dart' show setWalletCaps;
import 'package:alsrori_app/screens/feed/explore_screen.dart';

void main() {
  setUp(() {
    setWalletCaps({'ads_write': true, 'transfer': true, 'convert': true});
    moneyStatusFetcher = (path) async => {'statusCode': 200, 'body': {'data': {'ads_app_enabled': 1, 'transfers_app_enabled': 1}}};
  });
  testWidgets('wallet tab fits 390px', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        walletProvider.overrideWith((ref) async => {
              'wallet_enabled': true,
              'points_enabled': true,
              'balance_formatted': '\$12.50',
              'transactions': [
                {'node_type': 'recharge', 'amount': '10.00', 'type': 'in', 'date': '2026-10-01'}
              ],
              'points': 120,
              'points_log': [],
            })
      ],
      child: const MaterialApp(home: Scaffold(body: WalletTab())),
    ));
    await tester.pumpAndSettle();
    final card = tester.getRect(find.byType(Card).first);
    // ignore: avoid_print
    print('card rect: $card');
    final foot = tester.getRect(find.textContaining('Top-up and paying'));
    // ignore: avoid_print
    print('footnote rect: $foot');
    expect(card.right, lessThanOrEqualTo(390));
    expect(foot.right, lessThanOrEqualTo(390));
  });
}
