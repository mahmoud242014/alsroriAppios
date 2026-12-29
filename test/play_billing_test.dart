import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/play_billing.dart';

class FakeProduct {
  final String id;
  final String price;
  final String title;
  FakeProduct(this.id, this.price, [this.title = 'pack']);
}

class FakeGateway implements BillingGateway {
  bool available = true;
  List<Object> products = [];
  final List<String> bought = [];
  final List<BillingPurchase> consumed = [];
  int restores = 0;
  bool consumeThrows = false;
  final _controller = StreamController<BillingPurchase>.broadcast();

  @override
  Future<bool> isAvailable() async => available;
  @override
  Future<List<Object>> queryProducts(Set<String> ids) async =>
      products.where((p) => ids.contains(idOf(p))).toList();
  @override
  String idOf(Object product) => (product as FakeProduct).id;
  @override
  String priceOf(Object product) => (product as FakeProduct).price;
  @override
  String titleOf(Object product) => (product as FakeProduct).title;
  @override
  Future<bool> buy(String productId) async {
    bought.add(productId);
    return true;
  }

  @override
  Future<void> consume(BillingPurchase purchase) async {
    if (consumeThrows) throw StateError('store refused to close the purchase');
    consumed.add(purchase);
  }

  @override
  Future<void> restore() async => restores++;
  @override
  Stream<BillingPurchase> get purchases => _controller.stream;

  void emit(BillingPurchase p) => _controller.add(p);
}

PlayBilling billingWith(FakeGateway gateway, {
  List<WalletPack> packs = const [],
  Future<SiteAnswer> Function(Map<String, String> fields)? verify,
}) =>
    PlayBilling(
      gateway: gateway,
      packs: () async => packs,
      verify: verify ?? (f) async => const SiteAnswer(200, {
            'status': 'success',
            'data': {'credited': 100, 'balance': '1100.00', 'already_credited': false},
          }),
    );

const pack100 = WalletPack(productId: 'wallet_pack_100', credit: 100, currency: 'EGP');
const purchase = BillingPurchase(
  productId: 'wallet_pack_100',
  token: 'tok-1',
  orderId: 'GPA.1',
);

void main() {
  test('a pack the store knows is offered at the store\'s price, and one it does not is listed as unavailable', () async {
    final g = FakeGateway()
      ..products = [FakeProduct('wallet_pack_100', 'EGP 100.00'), FakeProduct('wallet_pack_999', 'EGP 9.00')];
    final offers = await billingWith(g, packs: const [pack100, WalletPack(productId: 'wallet_pack_250', credit: 250, currency: 'EGP')]).offers();
    expect(offers.length, 2);
    final known = offers.firstWhere((o) => o.pack.productId == 'wallet_pack_100');
    expect(known.price, 'EGP 100.00');
    expect(known.available, isTrue);
    final unknown = offers.firstWhere((o) => o.pack.productId == 'wallet_pack_250');
    expect(unknown.available, isFalse);
    expect(unknown.price, isEmpty,
        reason: 'no price of the app\'s own: the figure beside a buy button is the store\'s');
  });

  test('nothing is offered when the store is unavailable or the site lists nothing', () async {
    final g = FakeGateway()..products = [FakeProduct('wallet_pack_100', 'x')];
    g.available = false;
    expect(await billingWith(g, packs: const [pack100]).offers(), isEmpty);
    g.available = true;
    expect(await billingWith(g, packs: const []).offers(), isEmpty);
  });

  test('the site\'s verify answer decides credit, in every branch of the table', () {
    final ok = readVerifyAnswer(const SiteAnswer(200, {
      'status': 'success',
      'data': {'credited': 100, 'balance': '1250.00', 'already_credited': false},
    }));
    expect(ok.ok, true);
    expect(ok.creditedAmount, 100);
    expect(ok.balance, '1250.00');

    final again = readVerifyAnswer(const SiteAnswer(200, {
      'status': 'success',
      'data': {'credited': 100, 'balance': '1250.00', 'already_credited': true},
    }));
    expect(again.ok, true, reason: 'a token credited before is a success, not an error');
    expect(again.alreadyCredited, true);

    final bad = readVerifyAnswer(const SiteAnswer(400, {'message': 'not purchased'}));
    expect(bad.ok, false);
    expect(bad.retryable, false);

    final other = readVerifyAnswer(const SiteAnswer(409, {}));
    expect(other.ok, false);
    expect(other.retryable, false);
    expect(other.problem, contains('another account'));

    final down = readVerifyAnswer(const SiteAnswer(503, {}));
    expect(down.ok, false);
    expect(down.retryable, true);
  });

  test('a purchase is consumed only after the site says the wallet was credited', () async {
    final g = FakeGateway();
    final out = await billingWith(g).settle(purchase);
    expect(out.ok, true);
    expect(g.consumed.single.token, 'tok-1');
  });

  test('a refusal is not consumed, so the token can be sent again', () async {
    final g = FakeGateway();
    final out = await billingWith(g, verify: (f) async => const SiteAnswer(400, {'message': 'not purchased'})).settle(purchase);
    expect(out.ok, false);
    expect(g.consumed, isEmpty);
  });

  test('a 5xx leaves the token alive and says it is worth trying again', () async {
    final g = FakeGateway();
    final out = await billingWith(g, verify: (f) async => const SiteAnswer(500, {})).settle(purchase);
    expect(out.ok, false);
    expect(out.retryable, true);
    expect(g.consumed, isEmpty);
  });

  test('a network failure while confirming is not a lost purchase', () async {
    final g = FakeGateway();
    final out = await billingWith(g, verify: (f) async => throw StateError('offline')).settle(purchase);
    expect(out.ok, false);
    expect(out.retryable, true);
    expect(g.consumed, isEmpty);
  });

  test('a credited purchase whose consume fails is reported as credited, not as lost', () async {
    final g = FakeGateway()..consumeThrows = true;
    final out = await billingWith(g).settle(purchase);
    expect(out.credited, true);
    expect(out.problem, contains('did not close'));
    expect(out.retryable, true);
  });

  test('the verify call carries the four fields the site reads', () async {
    final g = FakeGateway();
    Map<String, String>? sent;
    await billingWith(g, verify: (f) async {
      sent = f;
      return const SiteAnswer(200, {'status': 'success', 'data': {'credited': 100}});
    }).settle(purchase);
    expect(sent, {
      'product_id': 'wallet_pack_100',
      'purchase_token': 'tok-1',
      'order_id': 'GPA.1',
      'package_name': 'site.alsrori.app',
    });
  });

  test('a pending purchase is not sent to the site at all', () async {
    final g = FakeGateway();
    var called = 0;
    final flow = billingWith(g, verify: (f) async {
      called++;
      return const SiteAnswer(200, {'status': 'success', 'data': {'credited': 100}});
    });
    final results = <PurchaseOutcome>[];
    final sub = flow.handlePurchases().listen(results.add);
    g.emit(const BillingPurchase(productId: 'wallet_pack_100', token: '', pending: true));
    await Future<void>.delayed(Duration.zero);
    expect(called, 0);
    expect(results.single.ok, false);
    expect(g.consumed, isEmpty);
    await sub.cancel();
  });

  test('a purchase that arrives on the stream is verified and consumed', () async {
    final g = FakeGateway();
    final flow = billingWith(g);
    final results = <PurchaseOutcome>[];
    final sub = flow.handlePurchases().listen(results.add);
    g.emit(purchase);
    await Future<void>.delayed(Duration.zero);
    expect(results.single.ok, true);
    expect(g.consumed.single.token, 'tok-1');
    await sub.cancel();
  });

  test('recovery asks the store for purchases that never reached the site', () async {
    final g = FakeGateway();
    await billingWith(g).recover();
    expect(g.restores, 1);
  });
}
