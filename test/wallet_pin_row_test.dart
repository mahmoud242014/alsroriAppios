import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/feed/wallet_actions.dart' show WalletPinScreen;
import 'package:alsrori_app/screens/feed/wallet_summary_screen.dart';

/// The wallet PIN has to be settable from inside the app: the row opens the screen, and the screen
/// decides between set and change from the site's own pin_set, not from a guess.
void main() {
  Map<String, dynamic> answer() => {
        'statusCode': 200,
        'body': {
          'wallet_balance': '120.5',
          'points': 900,
          'points_value': '9',
          'currency': 'EGP',
          'withdraw_types': {
            'bank': {'enabled': true, 'min': '50'},
          }
        }
      };

  setUp(() {
    walletSummaryFetcher = (q) async => answer();
    walletPinStateReader = () async => false;
  });

  tearDown(() {
    walletSummaryFetcher = null;
    walletPinStateReader = () async => null;
  });

  Future<void> pump(WidgetTester t) async {
    await t.pumpWidget(const MaterialApp(home: WalletSummaryScreen()));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
  }

  testWidgets('the wallet screen offers the PIN, and nothing there sends him to the website', (t) async {
    await pump(t);
    expect(find.byKey(const ValueKey('wallet_pin_row')), findsOneWidget);
    expect(find.textContaining('on the site'), findsNothing);
    expect(find.textContaining('on the website'), findsNothing);
  });

  testWidgets('opening it with no PIN shows the set-PIN screen', (t) async {
    await pump(t);
    await t.tap(find.byKey(const ValueKey('wallet_pin_row')));
    await t.pumpAndSettle();
    expect(find.byType(WalletPinScreen), findsOneWidget);
    expect(find.byKey(const Key('pin_new')), findsOneWidget);
    expect(find.byKey(const Key('pin_current')), findsNothing);
  });

  testWidgets('an account that already has one gets the change form, with the current PIN first', (t) async {
    walletPinStateReader = () async => true;
    await pump(t);
    await t.tap(find.byKey(const ValueKey('wallet_pin_row')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('pin_current')), findsOneWidget);
    expect(find.byKey(const Key('pin_confirm')), findsOneWidget);
  });

  testWidgets('a failed PIN-state read still opens the screen instead of doing nothing', (t) async {
    walletPinStateReader = () async => null;
    await pump(t);
    await t.tap(find.byKey(const ValueKey('wallet_pin_row')));
    await t.pumpAndSettle();
    expect(find.byType(WalletPinScreen), findsOneWidget);
  });
}
