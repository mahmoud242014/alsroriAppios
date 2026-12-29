import 'dart:async';

import 'package:in_app_purchase/in_app_purchase.dart';

/// Selling wallet balance through Google Play Billing on Android.
///
/// The contract with the site is docs/play-billing-spec.md. Two rules shape this file:
///
/// * The price is Play's. The app displays it and never computes it.
/// * The credit is the site's. The client says which product was bought and hands over the token;
///   the number that lands in the wallet comes back from the site or the purchase did not happen.
///
/// A purchase is consumed only after the site confirms it credited the wallet, so a lost answer
/// leaves the token alive to be sent again rather than a paid-for pack that nobody can claim.

/// One pack, as the site describes it: what to ask Play for, and what it is worth.
class WalletPack {
  final String productId;
  final num credit;

  /// What the site sells this credit for, when it says. Display only, and only on the site's own
  /// route: on Play the store's price is what is charged, so the two are never added together or
  /// substituted for one another.
  final num? price;
  final String currency;
  const WalletPack({
    required this.productId,
    required this.credit,
    required this.currency,
    this.price,
  });

  /// The Play product id the site's pack is sold under. The site's `/wallet/packs` names the credit
  /// and the price but not a product, so the id follows the credit - the same naming the console
  /// uses for the packs that already exist (`wallet_pack_50` and so on). A site that does name a
  /// product keeps its name.
  static String productIdFor(num credit) {
    final whole = credit == credit.roundToDouble() ? credit.round().toString() : credit.toString();
    return 'wallet_pack_$whole';
  }

  static WalletPack? fromJson(Map m) {
    final credit = m['credit'];
    final creditValue = credit is num ? credit : num.tryParse('$credit');
    final named = (m['product_id'] ?? '').toString().trim();
    final id = named.isNotEmpty
        ? named
        : (creditValue != null && creditValue > 0 ? productIdFor(creditValue) : '');
    if (id.isEmpty) return null;
    final price = m['price'];
    return WalletPack(
      productId: id,
      credit: creditValue ?? 0,
      currency: (m['currency'] ?? 'EGP').toString(),
      price: price is num ? price : num.tryParse('$price'),
    );
  }
}

/// A pack the person can actually buy: the site's pack joined to the store's price and title.
/// A pack the store does not know about is not offered, and neither is a store product the site
/// does not list: Play would sell it and the site would refuse to credit it.
class PackOffer {
  final WalletPack pack;

  /// What Play charges for this pack, from the store's own product. Empty when the store does not
  /// know the product: the sheet then says it is not available instead of showing a number of its
  /// own, so the figure next to a buy button is always the figure Play will charge.
  final String price;
  final String title;
  final Object? raw;

  /// Whether the store can sell this pack right now.
  bool get available => raw != null && price.isNotEmpty;

  const PackOffer({
    required this.pack,
    required this.price,
    required this.title,
    required this.raw,
  });
}

/// What Play hands back when something is bought. Kept as plain fields so the flow can be tested
/// without a store.
class BillingPurchase {
  final String productId;
  final String token;
  final String orderId;
  final bool pending;
  final Object? raw;
  const BillingPurchase({
    required this.productId,
    required this.token,
    this.orderId = '',
    this.pending = false,
    this.raw,
  });
}

/// The store, behind an interface: everything the flow needs and nothing about how Play does it.
abstract class BillingGateway {
  Future<bool> isAvailable();
  Future<List<Object>> queryProducts(Set<String> ids);
  Future<bool> buy(String productId);
  Future<void> consume(BillingPurchase purchase);
  Future<void> restore();
  Stream<BillingPurchase> get purchases;

  /// The store's own fields for one product, without leaking the store's type into the flow.
  String priceOf(Object product);
  String titleOf(Object product);
  String idOf(Object product);
}

/// The site's answer to a verify call, in the shape the app already uses for every other route.
class SiteAnswer {
  final int statusCode;
  final Map body;
  const SiteAnswer(this.statusCode, this.body);
}

/// How a purchase ended, in terms the screen can show.
class PurchaseOutcome {
  /// The wallet was credited (or already had been) and the purchase is consumed.
  final bool credited;
  final bool alreadyCredited;
  final String balance;
  final num creditedAmount;

  /// Which purchase this came from, so a retry sends the same token instead of asking Google for a
  /// second one. A retry after a 5xx must not be a second purchase.
  final String productId;
  final String token;

  /// Why it did not work, in words. Null on success.
  final String? problem;

  /// Whether sending the same token again could work. A refusal cannot; a 5xx or a timeout can.
  final bool retryable;

  const PurchaseOutcome({
    this.credited = false,
    this.alreadyCredited = false,
    this.balance = '',
    this.creditedAmount = 0,
    this.problem,
    this.retryable = false,
    this.productId = '',
    this.token = '',
  });

  bool get ok => problem == null && credited;
}

/// The pack list from the site, joined to the store's prices.
///
/// Both sides have to know a pack for it to be offered: the site's list says what may be credited,
/// the store's list says what may be bought. An empty answer on either side offers nothing rather
/// than a button that would fail at the last step.
List<PackOffer> joinOffers({
  required List<WalletPack> packs,
  required List<Object> products,
  required BillingGateway gateway,
}) {
  final byId = <String, Object>{};
  for (final p in products) {
    byId[gateway.idOf(p)] = p;
  }
  final out = <PackOffer>[];
  for (final pack in packs) {
    final product = byId[pack.productId];
    if (product == null) {
      /* the site lists the pack but the store cannot sell it: it stays on the sheet, greyed, with
         "not available" instead of a price, so a member sees the pack exists and is not offered
         today rather than wondering where it went */
      out.add(PackOffer(pack: pack, price: '', title: '', raw: null));
      continue;
    }
    out.add(PackOffer(
      pack: pack,
      price: gateway.priceOf(product),
      title: gateway.titleOf(product),
      raw: product,
    ));
  }
  return out;
}

/// Reads the site's verify answer. Kept separate from the request so the table in the spec is the
/// only thing deciding what happens, and so every branch is a test.
PurchaseOutcome readVerifyAnswer(SiteAnswer answer) {
  final data = answer.body['data'];
  if (answer.statusCode == 200 && data is Map && '${answer.body['status']}' == 'success') {
    final already = data['already_credited'] == true;
    final credited = data['credited'];
    return PurchaseOutcome(
      credited: true,
      alreadyCredited: already,
      balance: (data['balance'] ?? '').toString(),
      creditedAmount: credited is num ? credited : num.tryParse('$credited') ?? 0,
    );
  }
  final said = (answer.body['message'] ?? answer.body['error'] ?? '').toString().trim();
  if (answer.statusCode == 409) {
    return PurchaseOutcome(
      problem: said.isEmpty
          ? 'this purchase belongs to another account'
          : said,
      retryable: false,
    );
  }
  if (answer.statusCode >= 400 && answer.statusCode < 500) {
    return PurchaseOutcome(
      problem: said.isEmpty ? 'the purchase could not be confirmed' : said,
      retryable: false,
    );
  }
  return PurchaseOutcome(
    problem: said.isEmpty ? 'the site could not be reached to confirm the purchase' : said,
    retryable: true,
  );
}

/// The flow: verify with the site, then consume. Never the other way round.
class PlayBilling {
  final BillingGateway gateway;

  /// POST to feed/wallet/play/verify. Injected so the flow can be tested without a site.
  final Future<SiteAnswer> Function(Map<String, String> fields) verify;

  /// GET feed/wallet/play/products.
  final Future<List<WalletPack>> Function() packs;

  static const String packageName = 'site.alsrori.app';

  PlayBilling({required this.gateway, required this.verify, required this.packs});

  /// The packs to show, or an empty list when either side has nothing to say.
  Future<List<PackOffer>> offers() async {
    if (!await gateway.isAvailable()) return const [];
    final listed = await packs();
    if (listed.isEmpty) return const [];
    final products = await gateway.queryProducts(listed.map((p) => p.productId).toSet());
    if (products.isEmpty) return const [];
    return joinOffers(packs: listed, products: products, gateway: gateway);
  }

  Future<bool> start(PackOffer offer) => gateway.buy(offer.pack.productId);

  /// The purchase stream, with each purchase already sent to the site and consumed if it landed.
  Stream<PurchaseOutcome> handlePurchases() => gateway.purchases.asyncMap(_settle);

  Future<PurchaseOutcome> _settle(BillingPurchase purchase) async {
    /* a pending purchase is not money yet: Google has not taken it, and the site must not credit
       it. It is left alone until it becomes a purchase or an error. */
    if (purchase.pending) {
      return const PurchaseOutcome(
        problem: 'the purchase is waiting for Google to confirm it',
        retryable: false,
      );
    }
    return settle(purchase);
  }

  /// Sends the token to the site and consumes only when the site says the wallet was credited.
  /// Safe to call again with the same token: the site answers already_credited and this consumes.
  Future<PurchaseOutcome> settle(BillingPurchase purchase) async {
    SiteAnswer answer;
    try {
      answer = await verify(<String, String>{
        'product_id': purchase.productId,
        'purchase_token': purchase.token,
        'order_id': purchase.orderId,
        'package_name': packageName,
      });
    } catch (e) {
      return PurchaseOutcome(
        problem: 'the site could not be reached to confirm the purchase',
        retryable: true,
        productId: purchase.productId,
        token: purchase.token,
      );
    }
    final outcome = readVerifyAnswer(answer);
    if (!outcome.ok) {
      return PurchaseOutcome(
        credited: outcome.credited,
        alreadyCredited: outcome.alreadyCredited,
        balance: outcome.balance,
        creditedAmount: outcome.creditedAmount,
        problem: outcome.problem,
        retryable: outcome.retryable,
        productId: purchase.productId,
        token: purchase.token,
      );
    }
    try {
      await gateway.consume(purchase);
    } catch (e) {
      /* the wallet is credited either way: a purchase left unconsumed can be bought again only
         after Google clears it, and the site's already_credited answer makes a retry safe */
      return PurchaseOutcome(
        credited: true,
        alreadyCredited: outcome.alreadyCredited,
        balance: outcome.balance,
        creditedAmount: outcome.creditedAmount,
        problem: 'the balance was added, but Google did not close the purchase',
        retryable: true,
        productId: purchase.productId,
        token: purchase.token,
      );
    }
    return PurchaseOutcome(
      credited: outcome.credited,
      alreadyCredited: outcome.alreadyCredited,
      balance: outcome.balance,
      creditedAmount: outcome.creditedAmount,
      productId: purchase.productId,
      token: purchase.token,
    );
  }

  /// Purchases that never reached the site: a crash between paying and confirming, a lost answer,
  /// a restart. Play hands them back on restore, and each one is settled the same way, so the
  /// person is credited without buying anything twice.
  Future<void> recover() => gateway.restore();
}

/// The real store, over package:in_app_purchase.
class PlayStoreGateway implements BillingGateway {
  final InAppPurchase _iap;
  PlayStoreGateway([InAppPurchase? iap]) : _iap = iap ?? InAppPurchase.instance;

  @override
  Future<bool> isAvailable() => _iap.isAvailable();

  @override
  Future<List<Object>> queryProducts(Set<String> ids) async {
    final response = await _iap.queryProductDetails(ids);
    return response.productDetails.cast<Object>();
  }

  @override
  String idOf(Object product) => (product as ProductDetails).id;

  @override
  String priceOf(Object product) => (product as ProductDetails).price;

  @override
  String titleOf(Object product) => (product as ProductDetails).title;

  @override
  Future<bool> buy(String productId) async {
    final response = await _iap.queryProductDetails({productId});
    if (response.productDetails.isEmpty) return false;
    final details = response.productDetails.first;
    /* autoConsume false: the pack is consumed only once the site has credited the wallet */
    return _iap.buyConsumable(
      purchaseParam: PurchaseParam(productDetails: details),
      autoConsume: false,
    );
  }

  @override
  Future<void> consume(BillingPurchase purchase) async {
    final raw = purchase.raw;
    if (raw is PurchaseDetails) await _iap.completePurchase(raw);
  }

  @override
  Future<void> restore() => _iap.restorePurchases();

  @override
  Stream<BillingPurchase> get purchases =>
      _iap.purchaseStream.map(_toPurchase).where((p) => p != null).cast<BillingPurchase>();

  BillingPurchase? _toPurchase(List<PurchaseDetails> list) {
    /* one event can carry several purchases; the stream is flattened by the caller, so the first
       unfinished one is the one to settle */
    for (final d in list) {
      switch (d.status) {
        case PurchaseStatus.purchased:
        case PurchaseStatus.restored:
          return BillingPurchase(
            productId: d.productID,
            token: d.verificationData.serverVerificationData,
            orderId: d.purchaseID ?? '',
            raw: d,
          );
        case PurchaseStatus.pending:
          return BillingPurchase(productId: d.productID, token: '', pending: true, raw: d);
        case PurchaseStatus.error:
        case PurchaseStatus.canceled:
          return BillingPurchase(
            productId: d.productID,
            token: '',
            pending: false,
            raw: d,
          );
      }
    }
    return null;
  }
}
