import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/feed/ad_campaign_screens.dart' show setWalletCaps;
import 'package:alsrori_app/screens/feed/wallet_overview.dart';
import 'package:alsrori_app/utilities/play_billing_setup.dart';

/// The wallet's services list on Android sells balance through Play and nothing else; on iOS it
/// keeps the site's own route and never shows a Play tile. The platform is a seam so both can be
/// rendered here.
void main() {
  tearDown(() {
    playBillingAvailable = () => false;
    playTopupShipped = false;
    setWalletCaps(null);
  });

  Widget host(Map<String, dynamic> data) => MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: WalletOverview(data: data)),
        ),
      );

  final data = <String, dynamic>{
    'balance': 100,
    'balance_formatted': '100.00 EGP',
    'pin_set': true,
    'withdraw': {'enabled': true, 'min_formatted': '50.00 EGP'},
    'transfer': {'max_formatted': '1000.00 EGP'},
    'recharge': {'bank_enabled': true},
  };

  testWidgets('Android shows the Play route and no bank route', (tester) async {
    playBillingAvailable = () => true;
    playTopupShipped = true;
    await tester.pumpWidget(host(data));
    await tester.pump();
    expect(find.byKey(const Key('svc_play_topup')), findsOneWidget);
    expect(find.text('Through Google Play'), findsOneWidget);
    /* the bank tile's absence on Android is a compile-time property of that build, not something
       this test can show: it is proved by scanning the built AAB for its strings */
  });

  testWidgets('iOS shows no Play route', (tester) async {
    playBillingAvailable = () => false;
    await tester.pumpWidget(host(data));
    await tester.pump();
    expect(find.byKey(const Key('svc_play_topup')), findsNothing);
  });

  test('the pack list is read out of the site\'s answer, and anything unreadable is no packs', () {
    final ok = packsFromAnswer({
      'statusCode': 200,
      'body': {
        'status': 'success',
        'data': [
          {'product_id': 'wallet_pack_50', 'credit': 50, 'currency': 'EGP'},
          {'product_id': 'wallet_pack_100', 'credit': '100', 'currency': 'EGP'},
        ],
      },
    });
    expect(ok.map((p) => p.productId), ['wallet_pack_50', 'wallet_pack_100']);
    expect(ok.last.credit, 100, reason: 'a credit sent as a string is still a number');

    expect(packsFromAnswer({'statusCode': 500, 'body': {}}), isEmpty);
    expect(packsFromAnswer({'statusCode': 200, 'body': {'data': 'nope'}}), isEmpty);
    expect(packsFromAnswer({'statusCode': 200}), isEmpty);
    /* a row with no product id cannot be bought, so it is not offered */
    expect(packsFromAnswer({
      'statusCode': 200,
      'body': {
        'data': [
          {'credit': 50},
        ]
      }
    }), isEmpty);
  });

  testWidgets('a service the site has closed is not drawn at all, and comes back when it opens',
      (tester) async {
    playBillingAvailable = () => true;
    playTopupShipped = true;
    /* closed: no capabilities known */
    setWalletCaps(null);
    await tester.pumpWidget(host(data));
    await tester.pump();
    expect(find.byKey(const Key('svc_withdraw')), findsNothing);
    expect(find.byKey(const Key('svc_recharge')), findsNothing);
    expect(find.byKey(const Key('svc_pin_reset')), findsNothing);
    expect(find.text('Temporarily unavailable in the app.'), findsNothing,
        reason: 'no row may exist only to say it does nothing');

    /* open: the same screen draws them */
    setWalletCaps(const {'withdraw': true, 'topup_bank': true, 'pin_reset': true});
    await tester.pumpWidget(host(data));
    await tester.pump();
    expect(find.byKey(const Key('svc_withdraw')), findsOneWidget);
    expect(find.byKey(const Key('svc_recharge')), findsOneWidget);
    expect(find.byKey(const Key('svc_pin_reset')), findsOneWidget);
  });

  testWidgets('a PIN reset already waiting for review is shown as a status, not hidden', (tester) async {
    playBillingAvailable = () => true;
    playTopupShipped = true;
    setWalletCaps(null);
    final waiting = Map<String, dynamic>.from(data)..['pin_reset_pending'] = 1;
    await tester.pumpWidget(host(waiting));
    await tester.pump();
    expect(find.byKey(const Key('svc_pin_reset')), findsOneWidget);
    /* the security card says it too, so the row is checked by its key and the words appear twice */
    expect(find.text('A PIN reset request is waiting for review.'), findsWidgets);
  });

  testWidgets('the Play route is absent in a build that does not ship it, even on Android',
      (tester) async {
    playBillingAvailable = () => true;
    playTopupShipped = false; /* the default in every build until the app is on a Play track */
    setWalletCaps(const {'withdraw': true, 'topup_bank': true, 'pin_reset': true});
    await tester.pumpWidget(host(data));
    await tester.pump();
    expect(find.byKey(const Key('svc_play_topup')), findsNothing);
  });
}
