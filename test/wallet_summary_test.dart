import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/feed/wallet_summary_screen.dart';

Map<String, dynamic> _answer() => {
      'statusCode': 200,
      'body': {
        'wallet_balance': '120.5',
        'market_balance': 40,
        'points': 900,
        'points_value': '9',
        'currency': 'EGP',
        'withdraw_types': {
          'bank': {'enabled': true, 'min': '50'},
          'vodafone': {'enabled': false, 'min': 25},
        }
      }
    };

void main() {
  test('the summary reads the site numbers and keeps only what it sent', () {
    final s = WalletSummary.from(_answer());
    expect(s.currency, 'EGP');
    expect(s.balances.length, 2);
    expect(s.balances.first.value, '120.50 EGP');
    expect(s.points, '900');
    expect(s.pointsValue, '9');
    expect(s.withdrawTypes.length, 2);
    final bank = s.withdrawTypes.firstWhere((t) => t.type == 'bank');
    expect(bank.enabled, isTrue);
    expect(bank.min, 50);
  });

  testWidgets('the screen draws the site minimum instead of a number of its own', (t) async {
    walletSummaryFetcher = (q) async => _answer();
    addTearDown(() => walletSummaryFetcher = null);
    await t.pumpWidget(const MaterialApp(home: WalletSummaryScreen()));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('wallet_points')), findsOneWidget);
    expect(find.byKey(const ValueKey('wallet_withdraw_bank')), findsOneWidget);
    expect(find.textContaining('50'), findsWidgets);
  });

  testWidgets('a failed read offers a retry, never a zero balance', (t) async {
    walletSummaryFetcher = (q) async => {'statusCode': 500, 'body': {}};
    addTearDown(() => walletSummaryFetcher = null);
    await t.pumpWidget(const MaterialApp(home: WalletSummaryScreen()));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('wallet_retry')), findsOneWidget);
    expect(find.byKey(const ValueKey('wallet_points')), findsNothing);
  });
}
