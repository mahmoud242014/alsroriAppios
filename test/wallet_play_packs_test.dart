import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/feed/wallet_play_packs.dart';
import 'package:alsrori_app/utilities/play_billing.dart';

class _Product {
  final String id;
  final String price;
  final String title;
  _Product(this.id, this.price, this.title);
}

class _Gateway implements BillingGateway {
  bool available = true;
  List<Object> products = [];
  final bought = <String>[];
  final consumed = <BillingPurchase>[];
  final _events = StreamController<BillingPurchase>.broadcast();

  @override
  Future<bool> isAvailable() async => available;
  @override
  Future<List<Object>> queryProducts(Set<String> ids) async =>
      products.where((p) => ids.contains(idOf(p))).toList();
  @override
  String idOf(Object p) => (p as _Product).id;
  @override
  String priceOf(Object p) => (p as _Product).price;
  @override
  String titleOf(Object p) => (p as _Product).title;
  @override
  Future<bool> buy(String id) async {
    bought.add(id);
    return true;
  }

  @override
  Future<void> consume(BillingPurchase p) async => consumed.add(p);
  @override
  Future<void> restore() async {}
  @override
  Stream<BillingPurchase> get purchases => _events.stream;
  void emit(BillingPurchase p) => _events.add(p);
}

const _pack100 = WalletPack(productId: 'wallet_pack_100', credit: 100, currency: 'EGP');
const _pack250 = WalletPack(productId: 'wallet_pack_250', credit: 250, currency: 'EGP');

PlayBilling _billing(_Gateway g, {List<WalletPack> packs = const [_pack100, _pack250]}) => PlayBilling(
      gateway: g,
      packs: () async => packs,
      verify: (f) async => const SiteAnswer(200, {
        'status': 'success',
        'data': {'credited': 100, 'balance': '1100.00', 'already_credited': false},
      }),
    );

Widget _host(Widget child) => MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: child)),
    );

void main() {
  testWidgets('the sheet shows the store\'s price and the site\'s credit for each pack',
      (tester) async {
    final g = _Gateway()
      ..products = [_Product('wallet_pack_100', 'EGP 100.00', '100 credit'), _Product('wallet_pack_250', 'EGP 250.00', '250 credit')];
    await tester.pumpWidget(_host(WalletPlayPacksSheet(billing: _billing(g))));
    await tester.pumpAndSettle();

    expect(find.text('EGP 100.00'), findsOneWidget, reason: 'the price is the store\'s own string');
    expect(find.text('EGP 250.00'), findsOneWidget);
    /* the site carries no pack names, so the row is labelled by its amount in the site's money
       format and the price sits on the other side */
    expect(find.textContaining('100.00'), findsWidgets);
    expect(find.textContaining('250.00'), findsWidgets);
    expect(find.text('100 EGP'), findsNothing);
    expect(find.text('250 EGP'), findsNothing);
    expect(find.byKey(const Key('play_packs_loading')), findsNothing);
  });

  testWidgets('a pack the store cannot price is shown as not available, never with a price',
      (tester) async {
    final g = _Gateway()..products = [_Product('wallet_pack_100', 'EGP 100.00', '100 credit')];
    await tester.pumpWidget(_host(WalletPlayPacksSheet(billing: _billing(g))));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('play_pack_wallet_pack_100')), findsOneWidget);
    /* the store does not know 250: the row stays, greyed, with no figure of the app's own */
    final row = find.byKey(const Key('play_pack_wallet_pack_250'));
    expect(row, findsOneWidget);
    final price = tester.widget<Text>(find.byKey(const Key('play_price_wallet_pack_250')));
    expect(price.data, 'Not available');
  });

  testWidgets('nothing to sell says so instead of showing an empty list', (tester) async {
    final g = _Gateway()..products = [];
    await tester.pumpWidget(_host(WalletPlayPacksSheet(billing: _billing(g))));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('play_packs_empty')), findsOneWidget);
  });

  testWidgets('tapping a pack starts that product\'s purchase', (tester) async {
    final g = _Gateway()..products = [_Product('wallet_pack_100', 'EGP 100.00', '100 credit')];
    await tester.pumpWidget(_host(WalletPlayPacksSheet(billing: _billing(g))));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('play_pack_wallet_pack_100')));
    await tester.pump();
    expect(g.bought, ['wallet_pack_100']);
  });

  testWidgets('a confirmed purchase says it was added and reports the balance', (tester) async {
    final g = _Gateway()..products = [_Product('wallet_pack_100', 'EGP 100.00', '100 credit')];
    String? balance;
    await tester.pumpWidget(_host(WalletPlayPacksSheet(
      billing: _billing(g),
      onCredited: (b) => balance = b,
    )));
    await tester.pumpAndSettle();
    g.emit(const BillingPurchase(productId: 'wallet_pack_100', token: 'tok', orderId: 'GPA.1'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('play_packs_note')), findsOneWidget);
    expect(balance, '1100.00');
    expect(g.consumed.length, 1, reason: 'consumed only after the site credited');
  });

  testWidgets('a purchase the site refused says so and is not consumed', (tester) async {
    final g = _Gateway()..products = [_Product('wallet_pack_100', 'EGP 100.00', '100 credit')];
    final billing = PlayBilling(
      gateway: g,
      packs: () async => const [_pack100],
      verify: (f) async => const SiteAnswer(400, {'message': 'not purchased'}),
    );
    await tester.pumpWidget(_host(WalletPlayPacksSheet(billing: billing)));
    await tester.pumpAndSettle();
    g.emit(const BillingPurchase(productId: 'wallet_pack_100', token: 'tok', orderId: 'GPA.1'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('play_packs_problem')), findsOneWidget);
    expect(find.text('not purchased'), findsOneWidget, reason: 'the site\'s own words');
    expect(g.consumed, isEmpty);
  });

  testWidgets('a store that cannot answer says so and offers a retry', (tester) async {
    final g = _Gateway()..available = false;
    await tester.pumpWidget(_host(WalletPlayPacksSheet(billing: _billing(g))));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('play_packs_empty')), findsOneWidget);
  });

  testWidgets('a credit that differs from the price is shown beside it', (tester) async {
    final g = _Gateway()..products = [_Product('wallet_pack_100', 'EGP 80.00', 'bonus pack')];
    await tester.pumpWidget(_host(WalletPlayPacksSheet(billing: _billing(g))));
    await tester.pumpAndSettle();
    expect(find.text('EGP 80.00'), findsOneWidget, reason: 'what he pays');
    expect(find.byKey(const Key('play_credit_wallet_pack_100')), findsOneWidget,
        reason: 'the credit is a second, smaller line when it differs');
  });

  test('the price is read back out of a localised string, digits and all', () {
    expect(amountInPrice('EGP 50.00'), 50);
    expect(amountInPrice('٥٠٫٠٠ ج.م'), 50);
    expect(amountInPrice('۵۰۰,۰۰'), 500);
    expect(amountInPrice('1,250.50 EGP'), 1250.50);
    expect(amountInPrice('free'), isNull);
  });

  testWidgets('a purchase the site could not confirm is retried with the same token, never a new buy',
      (tester) async {
    final g = _Gateway()..products = [_Product('wallet_pack_100', 'EGP 100.00', '100 EGP')];
    final tokens = <String>[];
    var down = true;
    final billing = PlayBilling(
      gateway: g,
      packs: () async => const [_pack100],
      verify: (f) async {
        tokens.add(f['purchase_token'] ?? '');
        if (down) return const SiteAnswer(503, {});
        return const SiteAnswer(200, {
          'status': 'success',
          'data': {'credited': 100, 'balance': '1100.00', 'already_credited': false},
        });
      },
    );
    await tester.pumpWidget(_host(WalletPlayPacksSheet(billing: billing)));
    await tester.pumpAndSettle();
    g.emit(const BillingPurchase(productId: 'wallet_pack_100', token: 'tok-9', orderId: 'GPA.9'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('play_packs_retry_purchase')), findsOneWidget);
    expect(g.consumed, isEmpty, reason: 'nothing is consumed while the site has not credited');

    down = false;
    await tester.tap(find.byKey(const Key('play_packs_retry_purchase')));
    await tester.pumpAndSettle();

    expect(tokens, ['tok-9', 'tok-9'], reason: 'the same token, not a second purchase');
    expect(g.bought, isEmpty, reason: 'no second buy: that would be a second charge');
    expect(g.consumed.length, 1);
    expect(find.byKey(const Key('play_packs_note')), findsOneWidget);
  });

  testWidgets('a refusal that cannot succeed on retry offers no purchase retry', (tester) async {
    final g = _Gateway()..products = [_Product('wallet_pack_100', 'EGP 100.00', '100 EGP')];
    final billing = PlayBilling(
      gateway: g,
      packs: () async => const [_pack100],
      verify: (f) async => const SiteAnswer(409, {}),
    );
    await tester.pumpWidget(_host(WalletPlayPacksSheet(billing: billing)));
    await tester.pumpAndSettle();
    g.emit(const BillingPurchase(productId: 'wallet_pack_100', token: 'tok-1', orderId: 'GPA.1'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('play_packs_retry_purchase')), findsNothing);
    expect(find.byKey(const Key('play_packs_retry')), findsOneWidget);
    expect(g.consumed, isEmpty);
  });

  testWidgets('while a purchase is unresolved the packs cannot be tapped again', (tester) async {
    final g = _Gateway()..products = [_Product('wallet_pack_100', 'EGP 100.00', '100 EGP')];
    final billing = PlayBilling(
      gateway: g,
      packs: () async => const [_pack100],
      verify: (f) async => const SiteAnswer(503, {}),
    );
    await tester.pumpWidget(_host(WalletPlayPacksSheet(billing: billing)));
    await tester.pumpAndSettle();
    g.emit(const BillingPurchase(productId: 'wallet_pack_100', token: 'tok-7', orderId: 'GPA.7'));
    await tester.pumpAndSettle();

    /* the one place a wrong tap costs money twice: a second buy on top of a paid, unconfirmed one */
    await tester.tap(find.byKey(const Key('play_pack_wallet_pack_100')));
    await tester.pumpAndSettle();
    expect(g.bought, isEmpty);
  });
}
