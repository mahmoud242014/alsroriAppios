import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/screens/feed/money_gifts.dart' show moneyStatusFetcher;
import 'package:alsrori_app/screens/feed/ad_campaign_screens.dart' show setWalletCaps;
import 'package:alsrori_app/screens/feed/wallet_actions.dart';

const data = {
  'balance': 20.5,
  'balance_formatted': '20.50\u00A0ج.م',
  'transfer': {'enabled': true, 'max': 5, 'max_formatted': '5.00\u00A0ج.م'},
  'convert_sources': [
    {'source': 'points', 'balance': 15.0, 'balance_formatted': '15.00\u00A0ج.م', 'points': 1500, 'points_per_currency': 100},
    {'source': 'market', 'balance': 0, 'balance_formatted': '0.00\u00A0ج.م'},
  ],
};

void main() {
  setUp(() {
    setWalletCaps({'ads_write': true, 'transfer': true, 'convert': true});
    moneyStatusFetcher = (path) async => {'statusCode': 200, 'body': {'data': {'ads_app_enabled': 1, 'transfers_app_enabled': 1}}};
  });
  late List<List<dynamic>> calls;
  int changed = 0;
  Map<String, dynamic> reply = {'statusCode': 200, 'body': {'data': {}}};
  Future<Map<String, dynamic>> fake(String p, Map<String, dynamic> b) async {
    calls.add([p, b]);
    return reply;
  }

  setUp(() {
    calls = [];
    changed = 0;
    reply = {'statusCode': 200, 'body': {'data': {}}};
  });

  Future<void> pump(WidgetTester t, Widget w, {bool bare = false}) async {
    t.view.physicalSize = const Size(640, 1800);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(home: bare ? w : Scaffold(body: SingleChildScrollView(child: w))));
    await t.pumpAndSettle();
  }

  test('amount parsing accepts only positive finite numbers', () {
    expect(parseWalletAmount('5'), 5);
    expect(parseWalletAmount(' 2,5 '), 2.5);
    expect(parseWalletAmount('0'), isNull);
    expect(parseWalletAmount('-1'), isNull);
    expect(parseWalletAmount('abc'), isNull);
    expect(parseWalletAmount('Infinity'), isNull);
    expect(parseWalletAmount(''), isNull);
  });

  testWidgets('only real functions show: send, top-up link, sources with a balance', (t) async {
    await pump(t, WalletActions(data: data, onChanged: () {}, post: fake, transfersAppEnabled: true));
    expect(find.byKey(const Key('wallet_send')), findsOneWidget);
    expect(find.byKey(const Key('wallet_topup')), findsNothing); // nothing opens outside the app
    expect(find.byKey(const Key('wallet_pin')), findsOneWidget);
    expect(find.byKey(const Key('convert_points')), findsOneWidget);
    expect(find.byKey(const Key('convert_market')), findsNothing); // zero balance
    await pump(t, WalletActions(data: const {'transfer': {'enabled': false}, 'convert_sources': []}, onChanged: () {}, post: fake));
    expect(find.byKey(const Key('wallet_send')), findsNothing);
  });

  testWidgets('convert: nothing sent until confirmed; over-balance blocked; one request', (t) async {
    await pump(t, WalletActions(data: data, onChanged: () => changed++, post: fake));
    await t.tap(find.text('Add to wallet'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('convert_amount')), '99');
    await t.enterText(find.byKey(const Key('convert_pin')), '12345678');
    await t.tap(find.byKey(const Key('convert_review')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('convert_confirm')), findsNothing); // above available
    await t.enterText(find.byKey(const Key('convert_amount')), '4.5');
    await t.enterText(find.byKey(const Key('convert_pin')), '123');
    await t.tap(find.byKey(const Key('convert_review')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('convert_confirm')), findsNothing); // PIN too short
    await t.enterText(find.byKey(const Key('convert_pin')), '١٢٣٤٥٦٧٨');
    await t.tap(find.byKey(const Key('convert_review')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('convert_confirm')), findsOneWidget);
    expect(find.textContaining('450'), findsOneWidget); // 4.5 money = 450 points debited at 100/unit
    expect(find.textContaining('4.50\u00A0ج.م'), findsOneWidget);
    expect(calls, isEmpty);
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(calls, isEmpty);
    await t.tap(find.text('Add to wallet'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('convert_pin')), '12345678');
    await t.tap(find.byKey(const Key('convert_review')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('convert_confirm')));
    await t.pumpAndSettle();
    expect(calls.length, 1);
    expect(calls[0][0], 'feed/wallet/convert');
    expect(calls[0][1], {'source': 'points', 'amount': '15', 'wallet_pin': '12345678'});
    expect(changed, 1);
  });

  testWidgets('send: validation, review dialog, single request, server error shown', (t) async {
    final users = [{'user_id': 7, 'user_name': 'sam', 'user_fullname': 'Sam Test'}];
    await pump(t, SendMoneyScreen(maxLabel: 'E5.00', max: 5, balance: 20.5, balanceLabel: 'E20.50', post: fake, search: (q) async => users), bare: true);
    await t.tap(find.byKey(const Key('send_go')));
    await t.pumpAndSettle();
    expect(find.text('You must search for a user to send money to'), findsOneWidget);
    await t.enterText(find.byKey(const Key('send_search')), 'sa');
    await t.testTextInput.receiveAction(TextInputAction.search);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('pick_7')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('send_amount')), '9');
    await t.enterText(find.byKey(const Key('send_pin')), '12345678');
    await t.tap(find.byKey(const Key('send_go')));
    await t.pumpAndSettle();
    expect(find.textContaining("You can't transfer more than"), findsOneWidget); // site max
    await t.enterText(find.byKey(const Key('send_amount')), '3');
    await t.enterText(find.byKey(const Key('send_pin')), '');
    await t.tap(find.byKey(const Key('send_go')));
    await t.pumpAndSettle();
    expect(find.text('Please enter your 8-digit PIN code to authorize this transaction'), findsOneWidget); // no PIN
    expect(calls, isEmpty);
    await t.enterText(find.byKey(const Key('send_pin')), '12345678');
    reply = {'statusCode': 400, 'body': {'message': 'There is no enough credit'}};
    await t.tap(find.byKey(const Key('send_go')));
    await t.pumpAndSettle();
    expect(calls, isEmpty);
    expect(find.textContaining('Sam Test'), findsWidgets);
    await t.tap(find.byKey(const Key('send_confirm')));
    await t.pumpAndSettle();
    expect(calls.length, 1);
    expect(calls[0][0], 'feed/wallet/transfer');
    expect(calls[0][1]['user_id'], '7');
    expect(calls[0][1]['amount'], '3');
    expect(calls[0][1]['wallet_pin'], '12345678');
    expect(calls[0][1]['event_id'] as String, matches(RegExp(r'^[A-Za-z0-9_-]{8,64}$')));
    expect(find.text('There is no enough credit'), findsOneWidget);
  });

  testWidgets('PIN screen: fields obscured, validation, current PIN only when one exists', (t) async {
    await pump(t, WalletPinScreen(hasPin: false, post: fake), bare: true);
    expect(find.byKey(const Key('pin_current')), findsNothing);
    expect(tester0(t, 'pin_new').obscureText, true);
    await t.enterText(find.byKey(const Key('pin_new')), '1234');
    await t.tap(find.byKey(const Key('pin_save')));
    await t.pumpAndSettle();
    expect(calls, isEmpty);
    await t.enterText(find.byKey(const Key('pin_new')), '12345678');
    await t.enterText(find.byKey(const Key('pin_confirm')), '12345679');
    await t.tap(find.byKey(const Key('pin_save')));
    await t.pumpAndSettle();
    expect(calls, isEmpty);
    await t.enterText(find.byKey(const Key('pin_confirm')), '12345678');
    await t.tap(find.byKey(const Key('pin_save')));
    await t.pumpAndSettle();
    expect(calls.length, 1);
    expect(calls[0][0], 'feed/wallet/pin');
    expect(calls[0][1], {'pin': '12345678', 'confirm_pin': '12345678'});
  });

  testWidgets('PIN change sends the current PIN', (t) async {
    await pump(t, WalletPinScreen(hasPin: true, post: fake), bare: true);
    await t.enterText(find.byKey(const Key('pin_current')), '11112222');
    await t.enterText(find.byKey(const Key('pin_new')), '12345678');
    await t.enterText(find.byKey(const Key('pin_confirm')), '12345678');
    await t.tap(find.byKey(const Key('pin_save')));
    await t.pumpAndSettle();
    expect(calls[0][1], {'pin': '12345678', 'confirm_pin': '12345678', 'current_pin': '11112222'});
  });

  test('PIN normalization maps Arabic and Persian digits and rejects the rest', () {
    expect(normalizePin(' ١٢٣٤٥٦٧٨ '), '12345678');
    expect(normalizePin('۱۲۳۴۵۶۷۸'), '12345678');
    expect(normalizePin('12-34 56a78'), '12345678');
    expect(validPin('1234567'), false);
    expect(validPin('123456789'), false);
  });
}

TextField tester0(WidgetTester t, String k) => t.widget<TextField>(find.byKey(Key(k)));
