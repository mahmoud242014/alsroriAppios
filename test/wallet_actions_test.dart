import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/screens/feed/wallet_actions.dart';

const data = {
  'balance': 20.5,
  'balance_formatted': 'E20.50',
  'transfer': {'enabled': true, 'max': 5, 'max_formatted': 'E5.00'},
  'convert_sources': [
    {'source': 'points', 'balance': 15.0, 'balance_formatted': 'E15.00'},
    {'source': 'market', 'balance': 0, 'balance_formatted': 'E0.00'},
  ],
};

void main() {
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
    await pump(t, WalletActions(data: data, onChanged: () {}, post: fake));
    expect(find.byKey(const Key('wallet_send')), findsOneWidget);
    expect(find.byKey(const Key('wallet_topup')), findsOneWidget);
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
    await t.tap(find.byKey(const Key('convert_review')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('convert_confirm')), findsNothing); // above available
    await t.enterText(find.byKey(const Key('convert_amount')), '4.5');
    await t.tap(find.byKey(const Key('convert_review')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('convert_confirm')), findsOneWidget);
    expect(calls, isEmpty);
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(calls, isEmpty);
    await t.tap(find.text('Add to wallet'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('convert_review')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('convert_confirm')));
    await t.pumpAndSettle();
    expect(calls.length, 1);
    expect(calls[0][0], 'feed/wallet/convert');
    expect(calls[0][1], {'source': 'points', 'amount': '15'});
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
    await t.tap(find.byKey(const Key('send_go')));
    await t.pumpAndSettle();
    expect(find.textContaining("You can't transfer more than"), findsOneWidget); // site max
    await t.enterText(find.byKey(const Key('send_amount')), '3');
    reply = {'statusCode': 400, 'body': {'message': 'There is no enough credit'}};
    await t.tap(find.byKey(const Key('send_go')));
    await t.pumpAndSettle();
    expect(calls, isEmpty);
    expect(find.textContaining('Sam Test'), findsWidgets);
    await t.tap(find.byKey(const Key('send_confirm')));
    await t.pumpAndSettle();
    expect(calls.length, 1);
    expect(calls[0][0], 'feed/wallet/transfer');
    expect(calls[0][1], {'user_id': '7', 'amount': '3'});
    expect(find.text('There is no enough credit'), findsOneWidget);
  });
}
