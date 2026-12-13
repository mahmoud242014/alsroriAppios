import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/screens/feed/ad_campaign_screens.dart';
import 'package:alsrori_app/screens/feed/wallet_money_screens.dart';
import 'package:alsrori_app/screens/feed/wallet_overview.dart';

const recharge = {
  'bank_enabled': true,
  'bank': {
    'name': 'Bank Misr',
    'account_number': '1234567890',
    'account_name': 'Alsrori Ltd',
    'routing': '',
    'country': 'EG',
    'note': 'Use your username'
  },
};
const wd = {
  'enabled': true,
  'min': 50,
  'min_formatted': 'ج50.00',
  'methods': ['paypal', 'skrill']
};

void main() {
  late List<List<dynamic>> calls;
  Map<String, dynamic> reply = {
    'statusCode': 200,
    'body': {'data': {}}
  };
  Future<Map<String, dynamic>> fake(String p, Map<String, dynamic> b) async {
    calls.add([p, b]);
    return reply;
  }

  Future<String?> upload(BuildContext c, void Function(bool) busy) async =>
      'photos/2026/11/receipt.jpg';

  setUp(() {
    calls = [];
    reply = {
      'statusCode': 200,
      'body': {'data': {}}
    };
    setWalletCaps({
      'topup_bank': true,
      'withdraw': true,
      'points_withdraw': true,
      'pin_reset': true
    });
    capsFetcher = (p) async => {'statusCode': 500, 'body': {}};
  });
  tearDown(() {
    walletCaps = null;
    walletCapsAt = null;
  });

  Future<void> pump(WidgetTester t, Widget w) async {
    t.view.physicalSize = const Size(800, 3000);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(home: w));
    await t.pumpAndSettle();
  }

  Future<void> tapKey(WidgetTester t, String k) async {
    await t.tap(find.byKey(Key(k)));
    await t.pumpAndSettle();
  }

  testWidgets(
      'recharge: one post with price, receipt and a key; retry reuses the key; changed amount gets a new key',
      (t) async {
    await pump(
        t,
        RechargeBankScreen(
            recharge: recharge,
            balanceLabel: 'ج20.50',
            post: fake,
            uploader: upload));
    await t.enterText(find.byKey(const Key('recharge_price')), '12.5');
    await tapKey(t, 'recharge_receipt');
    reply = {'statusCode': 500, 'body': {}};
    await tapKey(t, 'recharge_submit');
    expect(find.byKey(const ValueKey('money-review')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('money-confirm')));
    await t.pumpAndSettle();
    expect(calls.length, 1);
    expect(calls[0][0], 'feed/wallet/topup/bank');
    expect(calls[0][1]['price'], '12.50');
    expect(calls[0][1]['bank_receipt'], 'photos/2026/11/receipt.jpg');
    final k1 = calls[0][1]['idempotency_key'];
    expect(k1, isNotEmpty);
    expect(find.byKey(const Key('money_error')),
        findsOneWidget); // failed: stays on the form
    await tapKey(t, 'recharge_submit');
    await t.tap(find.byKey(const ValueKey('money-confirm')));
    await t.pumpAndSettle();
    expect(calls.length, 2);
    expect(calls[1][1]['idempotency_key'], k1); // same intent, same key
    await t.enterText(find.byKey(const Key('recharge_price')), '20');
    await tapKey(t, 'recharge_submit');
    await t.tap(find.byKey(const ValueKey('money-confirm')));
    await t.pumpAndSettle();
    expect(calls.length, 3);
    expect(
        calls[2][1]['idempotency_key'], isNot(k1)); // changed payload, new key
  });

  testWidgets('recharge: off when the site turned bank transfer off',
      (t) async {
    await pump(
        t,
        RechargeBankScreen(
            recharge: const {'bank_enabled': false},
            balanceLabel: 'ج1',
            post: fake,
            uploader: upload));
    expect(find.byKey(const Key('recharge_off')), findsOneWidget);
    expect(find.byKey(const Key('recharge_submit')), findsNothing);
  });

  Future<void> fillWd(WidgetTester t,
      {String amount = '60', String pin = '12345678'}) async {
    await t.tap(find.byKey(const Key('withdraw_method')));
    await t.pumpAndSettle();
    await t.tap(find.text('paypal').last);
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('withdraw_dest')), 'me@example.com');
    await t.enterText(find.byKey(const Key('withdraw_amount')), amount);
    await t.enterText(find.byKey(const Key('withdraw_pin')), pin);
  }

  testWidgets(
      'withdraw: min, balance, PIN checks send nothing; review hides the PIN; one post carries it',
      (t) async {
    await pump(
        t,
        WithdrawScreen(
            points: false,
            withdraw: wd,
            available: 100,
            moneyLabel: 'ج100.00',
            post: fake));
    await fillWd(t, amount: '10');
    await tapKey(t, 'withdraw_submit');
    expect(find.textContaining('50.00'), findsWidgets); // minimum message
    await t.enterText(find.byKey(const Key('withdraw_amount')), '500');
    await tapKey(t, 'withdraw_submit');
    expect(find.byKey(const ValueKey('money-review')), findsNothing);
    await t.enterText(find.byKey(const Key('withdraw_amount')), '60');
    await t.enterText(find.byKey(const Key('withdraw_pin')), '123');
    await tapKey(t, 'withdraw_submit');
    expect(find.byKey(const ValueKey('money-review')), findsNothing);
    expect(calls, isEmpty);
    await t.enterText(find.byKey(const Key('withdraw_pin')), '12345678');
    await tapKey(t, 'withdraw_submit');
    expect(find.byKey(const ValueKey('money-review')), findsOneWidget);
    expect(find.textContaining('60.00'), findsOneWidget);
    expect(
        find.descendant(
            of: find.byKey(const ValueKey('money-review')),
            matching: find.textContaining('me@example.com')),
        findsOneWidget);
    expect(
        find.descendant(
            of: find.byKey(const ValueKey('money-review')),
            matching: find.textContaining('12345678')),
        findsNothing);
    await t.tap(find.byKey(const ValueKey('money-confirm')));
    await t.pumpAndSettle();
    expect(calls.length, 1);
    expect(calls[0][0], 'feed/wallet/withdraw');
    expect(calls[0][1]['wallet_pin'], '12345678');
    expect(calls[0][1]['method'], 'paypal');
    expect(calls[0][1]['amount'], '60.00');
  });

  testWidgets(
      'withdraw: gated flag shows the message and posts nothing; points review names the points debited',
      (t) async {
    setWalletCaps({'withdraw': false, 'points_withdraw': true});
    await pump(
        t,
        WithdrawScreen(
            points: false,
            withdraw: wd,
            available: 100,
            moneyLabel: 'ج100.00',
            post: fake));
    await fillWd(t);
    await tapKey(t, 'withdraw_submit');
    expect(find.byKey(const ValueKey('unavailable-dialog')), findsOneWidget);
    expect(calls, isEmpty);
    await t.tap(find.byType(TextButton).last);
    await t.pumpAndSettle();
    await pump(
        t,
        WithdrawScreen(
            points: true,
            withdraw: wd,
            available: 1501.87,
            moneyLabel: 'ج1,501.87',
            pointsPerUnit: 100,
            post: fake));
    await fillWd(t, amount: '60');
    await tapKey(t, 'withdraw_submit');
    expect(find.textContaining('6000'), findsOneWidget); // 60 x 100 points
    final rv = find.byKey(const ValueKey('money-review'));
    expect(
        find.descendant(
            of: rv, matching: find.textContaining('Points deducted now')),
        findsOneWidget);
    expect(
        find.descendant(
            of: rv,
            matching: find.textContaining('Cash payout after approval')),
        findsOneWidget);
    expect(
        find.descendant(
            of: rv, matching: find.textContaining('points are returned')),
        findsOneWidget);
    expect(
        find.descendant(
            of: rv, matching: find.textContaining('Deducted from wallet now')),
        findsNothing);
    await t.tap(find.byKey(const ValueKey('money-confirm')));
    await t.pumpAndSettle();
    expect(calls.single[0], 'feed/points/withdraw');
  });

  testWidgets(
      'withdraw: off screen when the site disables it or lists no method',
      (t) async {
    await pump(
        t,
        WithdrawScreen(
            points: false,
            withdraw: const {'enabled': true, 'methods': []},
            available: 1,
            moneyLabel: 'ج1',
            post: fake));
    expect(find.byKey(const Key('withdraw_off')), findsOneWidget);
  });

  testWidgets('PIN reset: needs name, phone and ID; gated or confirmed once',
      (t) async {
    await pump(t, PinResetRequestScreen(post: fake, uploader: upload));
    await tapKey(t, 'reset_submit');
    expect(find.byKey(const Key('money_error')), findsOneWidget);
    await t.enterText(find.byKey(const Key('reset_name')), 'Sara Ali');
    await t.enterText(find.byKey(const Key('reset_phone')), '01000000000');
    await tapKey(t, 'reset_submit');
    expect(calls, isEmpty); // no ID yet
    await tapKey(t, 'reset_doc');
    await tapKey(t, 'reset_submit'); // WhatsApp is required on the site too
    expect(find.byKey(const Key('money_error')), findsOneWidget);
    expect(find.byKey(const ValueKey('unavailable-dialog')), findsNothing);
    expect(find.byKey(const ValueKey('money-review')), findsNothing);
    expect(calls, isEmpty);
    await t.enterText(find.byKey(const Key('reset_wa')), '01000000001');
    setWalletCaps({'pin_reset': false});
    await tapKey(t, 'reset_submit');
    expect(find.byKey(const ValueKey('unavailable-dialog')), findsOneWidget);
    await t.tap(find.byType(TextButton).last);
    await t.pumpAndSettle();
    expect(calls, isEmpty);
    setWalletCaps({'pin_reset': true});
    await tapKey(t, 'reset_submit');
    await t.tap(find.byKey(const ValueKey('money-confirm')));
    await t.pumpAndSettle();
    expect(calls.single[0], 'feed/wallet/pin/reset');
    expect(calls.single[1]['id_document'], 'photos/2026/11/receipt.jpg');
  });

  testWidgets(
      'overview: a service the site has closed is absent, not apologetic; open screens when true',
      (t) async {
    final data = <String, dynamic>{
      'balance': 20.5,
      'balance_formatted': 'ج20.50',
      'pin_set': true,
      'withdraw': wd,
      'recharge': recharge,
      'convert_sources': []
    };
    setWalletCaps({'topup_bank': false, 'withdraw': false, 'pin_reset': false});
    await pump(
        t,
        Scaffold(
            body: SingleChildScrollView(child: WalletOverview(data: data))));
    /* a row that exists only to say it does nothing in the app is a dead end on his own screen */
    expect(find.byKey(const Key('svc_recharge')), findsNothing);
    expect(find.byKey(const Key('svc_withdraw')), findsNothing);
    expect(find.byKey(const Key('svc_pin_reset')), findsNothing);
    expect(find.text('Temporarily unavailable in the app.'), findsNothing);
    setWalletCaps({'topup_bank': true, 'withdraw': true, 'pin_reset': true});
    await pump(
        t,
        Scaffold(
            body: SingleChildScrollView(child: WalletOverview(data: data))));
    await tapKey(t, 'svc_recharge');
    expect(find.byType(RechargeBankScreen), findsOneWidget);
  });

  testWidgets(
      'overview: site bank-transfer switch off or missing draws no recharge row, even when the app flag is true',
      (t) async {
    setWalletCaps({'topup_bank': true, 'withdraw': true, 'pin_reset': true});
    for (final rc in [
      <String, dynamic>{'bank_enabled': false},
      <String, dynamic>{}
    ]) {
      final data = <String, dynamic>{
        'balance': 20.5,
        'balance_formatted': 'ج20.50',
        'pin_set': true,
        'withdraw': wd,
        'recharge': rc,
        'convert_sources': []
      };
      await pump(
          t,
          Scaffold(
              body: SingleChildScrollView(child: WalletOverview(data: data))));
      expect(find.byKey(const Key('svc_recharge')), findsNothing,
          reason: 'the site has no bank route to offer, so there is no row');
      expect(find.text('Wallet recharge is not available on Alsrori right now.'),
          findsNothing);
    }
  });

  testWidgets(
      'overview: Forgot PIN tile is inert unless the server flag pin_reset is exactly true; opens the request screen when true; hidden without a PIN; inert while a request is pending',
      (t) async {
    Map<String, dynamic> data({bool pinSet = true, bool pending = false}) => {
          'balance': 20.5,
          'balance_formatted': 'ج20.50',
          'pin_set': pinSet,
          'pin_reset_pending': pending,
          'withdraw': wd,
          'recharge': recharge,
          'convert_sources': []
        };
    Future<void> show(Map<String, dynamic> d) => pump(t,
        Scaffold(body: SingleChildScrollView(child: WalletOverview(data: d))));
    for (final bad in [false, null, 'true', 1]) {
      setWalletCaps({'topup_bank': true, 'withdraw': true, 'pin_reset': bad});
      await show(data());
      expect(find.byKey(const Key('svc_pin_reset')), findsNothing,
          reason: 'flag $bad keeps it closed, and a closed row is not drawn');
    }
    setWalletCaps({'topup_bank': true, 'withdraw': true, 'pin_reset': true});
    await show(data(pending: true));
    expect(find.byKey(const Key('svc_pin_reset')), findsOneWidget,
        reason: 'a request already waiting is a status worth showing');
    await t.tap(find.byKey(const Key('svc_pin_reset')));
    await t.pumpAndSettle();
    expect(find.byType(PinResetRequestScreen), findsNothing,
        reason: 'pending request: inert');
    await show(data(pinSet: false));
    expect(find.byKey(const Key('svc_pin_reset')), findsNothing,
        reason: 'no PIN: nothing to reset');
    await show(data());
    await tapKey(t, 'svc_pin_reset');
    expect(find.byType(PinResetRequestScreen), findsOneWidget);
  });

  testWidgets(
      'overview: closing the PIN request screen re-reads the wallet once (read-only), even when the request was refused',
      (t) async {
    setWalletCaps({'topup_bank': true, 'withdraw': true, 'pin_reset': true});
    var reads = 0;
    await pump(
        t,
        Scaffold(
            body: SingleChildScrollView(
                child: WalletOverview(
                    onChanged: () => reads++,
                    data: {
                      'balance': 1,
                      'balance_formatted': '1',
                      'pin_set': true,
                      'pin_reset_pending': false,
                      'withdraw': wd,
                      'recharge': recharge,
                      'convert_sources': []
                    }))));
    await tapKey(t, 'svc_pin_reset');
    expect(find.byType(PinResetRequestScreen), findsOneWidget);
    expect(reads, 0, reason: 'nothing re-read while the screen is open');
    t.state<NavigatorState>(find.byType(Navigator)).pop();
    await t.pumpAndSettle();
    expect(reads, 1);
  });

  testWidgets(
      'private ID upload: sends nothing to data/upload, returns the opaque token, failure shows an error and no token',
      (t) async {
    final sent = <String>[];
    var resp = <String, dynamic>{
      'statusCode': 200,
      'body': {
        'data': {'token': 'tok_abc'}
      }
    };
    pinIdPicker = () async => '/tmp/id.jpg';
    pinIdUploadSend = (p) async {
      sent.add(p);
      return resp;
    };
    String? out;
    var busy = <bool>[];
    await pump(
        t,
        Scaffold(
            body: Builder(
                builder: (c) => TextButton(
                    key: const Key('go'),
                    onPressed: () async {
                      out = await defaultPinIdUploader(c, busy.add);
                    },
                    child: const Text('go')))));
    await tapKey(t, 'go');
    expect(sent, ['/tmp/id.jpg']);
    expect(out, 'tok_abc');
    expect(busy, [true, false]);
    for (final bad in [
      <String, dynamic>{'statusCode': 403, 'body': {}},
      <String, dynamic>{
        'statusCode': 200,
        'body': {'data': 'photos/x.jpg'}
      },
      <String, dynamic>{
        'statusCode': 200,
        'body': {
          'data': {'token': ''}
        }
      }
    ]) {
      resp = bad;
      out = 'unset';
      await tapKey(t, 'go');
      expect(out, isNull, reason: '$bad');
      expect(find.text('Could not upload the ID photo. Try again.'),
          findsOneWidget);
    }
    pinIdPicker = () async => null;
    sent.clear();
    out = 'unset';
    await tapKey(t, 'go');
    expect(out, isNull);
    expect(sent, isEmpty);

    /* the server's own reason is shown when it gives one (upload route refusal) */
    pinIdPicker = () async => '/tmp/id.jpg';
    resp = {
      'statusCode': 400,
      'body': {'message': 'Upload is temporarily unavailable, please try again later'}
    };
    out = 'unset';
    await tapKey(t, 'go');
    expect(out, isNull);
    expect(find.text('Upload is temporarily unavailable, please try again later'), findsOneWidget);

    /* a picker that throws (for example a denied photo permission) is caught and explained */
    pinIdPicker = () async => throw Exception('denied');
    sent.clear();
    out = 'unset';
    await tapKey(t, 'go');
    expect(out, isNull);
    expect(sent, isEmpty);
    expect(find.text('Could not open your photos. Check the photo permission in Settings.'), findsOneWidget);
  });
}
