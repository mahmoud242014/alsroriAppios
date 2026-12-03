import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/screens/feed/money_gifts.dart' show moneyStatusFetcher;
import 'package:alsrori_app/screens/feed/ad_campaign_screens.dart';
import 'package:alsrori_app/screens/feed/wallet_actions.dart';

const walletData = {
  'balance': 20.5,
  'balance_formatted': 'E20.50',
  'pin_set': true,
  'transfer': {'enabled': true, 'max': 5, 'max_formatted': 'E5.00'},
  'convert_sources': [
    {'source': 'points', 'balance': 15.0, 'balance_formatted': 'E15.00', 'points': 1500, 'points_per_currency': 100},
  ],
};
const camp = {'campaign_id': '11', 'campaign_title': 'Sale', 'status': 'active'};

void main() {
  late List<String> calls;
  Future<Map<String, dynamic>> fake(String p, Map<String, dynamic> b) async {
    calls.add(p);
    return {'statusCode': 200, 'body': {'data': {}}};
  }

  setUp(() {
    calls = [];
    walletCaps = null;
    walletCapsAt = null;
    capsFetcher = (p) async => {'statusCode': 500, 'body': {}};
  });
  tearDown(() {
    walletCaps = null;
    walletCapsAt = null;
  });

  test('only an explicit true allows; absent, malformed, non-boolean and stale flags block', () {
    expect(capBlocked('transfer'), true); // nothing known
    setWalletCaps(null);
    expect(capBlocked('transfer'), true); // no capabilities in the payload
    setWalletCaps('yes');
    expect(capBlocked('transfer'), true); // malformed
    setWalletCaps({'transfer': 'true', 'convert': 1, 'ads_write': null});
    expect(capBlocked('transfer'), true);
    expect(capBlocked('convert'), true);
    expect(capBlocked('ads_write'), true);
    setWalletCaps({'transfer': true, 'convert': false});
    expect(capBlocked('transfer'), false);
    expect(capBlocked('convert'), true);
    expect(capBlocked('missing_key'), true);
    walletCapsAt = DateTime.now().subtract(walletCapsTtl + const Duration(seconds: 1));
    expect(capBlocked('transfer'), true); // stale
  });

  Future<void> pumpW(WidgetTester t, Widget w) async {
    t.view.physicalSize = const Size(800, 2400);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: w))));
    await t.pumpAndSettle();
  }

  testWidgets('send money follows the site status switch (feed/money/status), not wallet capabilities', (t) async {
    final fetched = <String>[];
    Map<String, dynamic> body(Object? flag) => {'statusCode': 200, 'body': {'data': {'transfers_app_enabled': flag, 'gifts_app_enabled': 1}}};
    final answers = <Future<Map<String, dynamic>> Function()>[
      () async => body(0),
      () async => body('yes'),
      () async => {'statusCode': 500, 'body': {}},
      () async => throw Exception('offline'),
    ];
    for (final a in answers) {
      moneyStatusFetcher = (path) {
        fetched.add(path);
        return a();
      };
      setWalletCaps({'transfer': true}); /* capabilities saying yes must not open a closed switch */
      await pumpW(t, WalletActions(data: walletData, onChanged: () {}, post: fake, transfersAppEnabled: true));
      await t.tap(find.byKey(const Key('wallet_send')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('unavailable-dialog')), findsOneWidget);
      expect(find.byType(SendMoneyScreen), findsNothing);
      await t.tap(find.byType(TextButton).last);
      await t.pumpAndSettle();
    }
    expect(calls, isEmpty);
    expect(fetched.toSet(), {'feed/money/status'});
    // switch on: opens the form even though the wallet payload carries no capabilities at all
    for (final caps in <dynamic>[null, {'transfer': false}]) {
      setWalletCaps(caps);
      moneyStatusFetcher = (path) async => body(1);
      await pumpW(t, WalletActions(data: walletData, onChanged: () {}, post: fake, transfersAppEnabled: true));
      await t.tap(find.byKey(const Key('wallet_send')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('unavailable-dialog')), findsNothing);
      expect(find.byType(SendMoneyScreen), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    }
    expect(calls, isEmpty, reason: 'opening the form sends nothing');
  });

  testWidgets('convert: gated or unknown shows the message and posts nothing', (t) async {
    for (final caps in <dynamic>[
      {'convert': false, 'unavailable_message': 'Temporarily unavailable test'},
      null,
    ]) {
      setWalletCaps(caps);
      late BuildContext ctx;
      await t.pumpWidget(MaterialApp(home: Builder(builder: (c) {
        ctx = c;
        return const SizedBox();
      })));
      final f = convertToWallet(ctx, {'source': 'points', 'balance': 5, 'points_per_currency': 100}, fake);
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('unavailable-dialog')), findsOneWidget);
      await t.tap(find.byType(TextButton));
      await t.pumpAndSettle();
      expect(await f, isNull);
    }
    expect(calls, isEmpty);
  });

  testWidgets('campaign stop/resume/delete: gated or unknown shows the message and posts nothing', (t) async {
    for (final action in ['stop', 'resume', 'delete']) {
      setWalletCaps({'ads_write': false, 'unavailable_message': 'Temporarily unavailable test'});
      late BuildContext ctx;
      await t.pumpWidget(MaterialApp(home: Builder(builder: (c) {
        ctx = c;
        return const SizedBox();
      })));
      final f = campaignAction(ctx, camp, action, post: fake);
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('unavailable-dialog')), findsOneWidget);
      expect(find.byKey(const ValueKey('ad-action-confirm')), findsNothing);
      await t.tap(find.byType(TextButton));
      await t.pumpAndSettle();
      expect(await f, false);
    }
    expect(calls, isEmpty);
  });

  testWidgets('ad create/edit form: gated submit shows the message and posts nothing', (t) async {
    setWalletCaps({'ads_write': false});
    t.view.physicalSize = const Size(800, 6000);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(home: CampaignFormScreen(info: const {}, post: fake)));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('ad-submit')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('unavailable-dialog')), findsOneWidget);
    expect(calls, isEmpty);
  });

  test('unknown or stale flags are refreshed from the server; a failed refresh stays blocked', () async {
    var fetches = 0;
    capsFetcher = (p) async {
      fetches++;
      return {'statusCode': 200, 'body': {'data': {'capabilities': {'transfer': true, 'convert': false}}}};
    };
    expect(await capBlockedRefreshing('transfer'), false);
    expect(await capBlockedRefreshing('convert'), true);
    expect(fetches, 1); // fresh flags are not fetched again
    walletCapsAt = DateTime.now().subtract(walletCapsTtl + const Duration(seconds: 1));
    capsFetcher = (p) async => {'statusCode': 500, 'body': {}};
    expect(await capBlockedRefreshing('transfer'), true);
  });

  test('each gated money action has its own reason; unknown flags have none', () {
    final seen = <String>{};
    for (final f in ['transfer', 'convert', 'withdraw', 'points_withdraw', 'topup_bank', 'ads_write', 'pin_reset']) {
      final r = unavailableReason(f);
      expect(r, isNotEmpty, reason: f);
      seen.add(r);
    }
    expect(seen.length, 7);
    expect(unavailableReason(null), '');
    expect(unavailableReason('something_else'), '');
  });
}
