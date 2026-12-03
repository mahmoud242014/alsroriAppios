import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:alsrori_app/screens/feed/money_gifts.dart' show moneyStatusFetcher;
import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/screens/feed/ad_campaign_screens.dart' show setWalletCaps;
import 'package:alsrori_app/screens/feed/points_screen.dart';
import 'package:alsrori_app/screens/feed/wallet_overview.dart';
import 'package:alsrori_app/screens/feed/wallet_actions.dart' show pointsLine, WalletActions, SendMoneyScreen, WalletPinScreen;

const points = <String, dynamic>{
  'points': 150187, 'points_per_currency': 100, 'money_value': 1501.87, 'money_value_formatted': 'ج1,501.87', 'daily_limit': 1000, 'remaining_today': 945,
  'rules': [{'key': 'post_view', 'points': 0.001}, {'key': 'follow', 'points': 5}],
  'transfer_to_wallet': true,
  'withdraw': {'enabled': true, 'min': 50, 'min_formatted': 'ج50.00'},
  'withdrawals': [],
  'transactions': [
    {'points': 0.001, 'is_added': true, 'node_type': 'post_view', 'time': '2026-11-29 01:00:19'},
    {'points': 5, 'is_added': false, 'node_type': 'gift', 'time': '2026-11-29 01:01:00'},
  ],
};

void main() {
  setUp(() {
    setWalletCaps({'ads_write': true, 'transfer': true, 'convert': true});
    moneyStatusFetcher = (path) async => {'statusCode': 200, 'body': {'data': {'ads_app_enabled': 1, 'transfers_app_enabled': 1}}};
  });
  testWidgets('points page shows balance, money value, limit, rules and signed history', (t) async {
    t.view.physicalSize = const Size(1200, 6000);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(child: MaterialApp(home: Scaffold(body: PointsBody(data: points, onChanged: () {})))));
    expect(find.text('150187 Points'), findsOneWidget);
    expect(find.text('ج1,501.87'), findsOneWidget);
    expect(find.byKey(const Key('points_limit')), findsOneWidget);
    expect(find.byKey(const Key('rule_post_view')), findsOneWidget);
    expect(find.byKey(const Key('rule_follow')), findsOneWidget);
    expect(find.byKey(const Key('points_to_wallet')), findsOneWidget);
    expect(find.text('+0.001'), findsOneWidget);
    expect(find.text('-5'), findsOneWidget);
    expect(find.byKey(const Key('points_withdraw_note')), findsOneWidget);
  });

  testWidgets('no wallet button when the site disallows points transfer', (t) async {
    t.view.physicalSize = const Size(1200, 6000);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final d = Map<String, dynamic>.from(points)..['transfer_to_wallet'] = false;
    await t.pumpWidget(ProviderScope(child: MaterialApp(home: Scaffold(body: PointsBody(data: d, onChanged: () {})))));
    expect(find.byKey(const Key('points_to_wallet')), findsNothing);
  });

  testWidgets('wallet overview is per-account: PIN status, limits and unbuilt services are stated', (t) async {
    const w = <String, dynamic>{'pin_set': false, 'points_enabled': true, 'transfer': {'enabled': true, 'max': 5, 'max_formatted': 'ج5.00'}, 'withdraw': {'enabled': true, 'min_formatted': 'ج50.00'}, 'convert_sources': [{'source': 'market', 'balance': 0, 'balance_formatted': 'ج0.00'}]};
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: SingleChildScrollView(child: WalletOverview(data: w)))));
    expect(find.text('Not Set'), findsOneWidget);
    expect(find.text('ج50.00'), findsOneWidget);
    expect(find.text('ج5.00'), findsOneWidget);
    expect(find.byKey(const Key('svc_recharge')), findsOneWidget);
    expect(find.byKey(const Key('svc_withdraw')), findsOneWidget);
    expect(find.byKey(const Key('svc_points')), findsOneWidget);
    expect(find.byKey(const Key('svc_market')), findsOneWidget);
    final w2 = Map<String, dynamic>.from(w)..['pin_set'] = true..['withdraw'] = {'enabled': false, 'min_formatted': 'ج50.00'};
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: WalletOverview(data: w2)))));
    expect(find.text('Active'), findsOneWidget);
    expect(find.byKey(const Key('svc_withdraw')), findsNothing);
  });

  // Exact live-shaped payload (GET feed/wallet convert_sources.points, read 2026-11-29):
// 150187 points at 100 points per unit is ج1,501.87, the site's own (1/ppc)*points.
  testWidgets('live-shaped points source: count and money value stay consistent', (t) async {
    const src = {'source': 'points', 'balance': 1501.8700000000001, 'balance_formatted': 'ج1,501.87', 'points': 150187, 'points_per_currency': 100};
    expect(pointsLine(src), '150187 points = ج1,501.87');
    expect((src['points'] as num) / (src['points_per_currency'] as num), closeTo(src['balance'] as num, 1e-9));
  });

  testWidgets('without a PIN, Send money asks to set the PIN first and does not open the send form', (t) async {
    t.view.physicalSize = const Size(1200, 3000);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    const w = <String, dynamic>{'pin_set': false, 'balance': 10, 'balance_formatted': 'ج10.00', 'transfer': {'enabled': true, 'max': 5, 'max_formatted': 'ج5.00'}, 'convert_sources': []};
    await t.pumpWidget(MaterialApp(home: Scaffold(body: WalletActions(data: w, onChanged: () {}, transfersAppEnabled: true))));
    await t.tap(find.byKey(const Key('wallet_send')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('pin_first_dialog')), findsOneWidget);
    expect(find.byType(SendMoneyScreen), findsNothing);
    await t.tap(find.byKey(const Key('pin_first_go')));
    await t.pumpAndSettle();
    expect(find.byType(WalletPinScreen), findsOneWidget);
  });
}
