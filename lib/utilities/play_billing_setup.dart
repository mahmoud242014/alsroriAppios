import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'functions.dart' show sendAPIRequest;
import 'play_billing.dart';

/// Whether the Play route is shipped in this build.
///
/// Off until the app exists on a Play track: Play Billing cannot answer a purchase before then, so
/// a tile in this build would be a button that fails at the last step. The code behind it is
/// finished and tested; this flag is the last thing to turn on.
const bool kPlayTopupShipped = bool.fromEnvironment('PLAY_TOPUP', defaultValue: false);

/// The flag the screen reads. Same value as [kPlayTopupShipped] in a build; a seam so the tile can
/// be rendered in a test that is not on Android and not in a Play-enabled build.
bool playTopupShipped = kPlayTopupShipped;

/// Whether this build sells wallet balance through Google Play.
///
/// Android only, and a seam rather than a bare `Platform.isAndroid` for the same reason the
/// composer's uploaders are seams: the wallet has to be renderable in a test that does not run on
/// Android. iOS keeps the site's own route, which is the decision on record.
bool Function() playBillingAvailable = () => !kIsWeb && Platform.isAndroid;

PlayBilling? _billing;

/// One billing object for the whole app: the purchase stream belongs to the store, and two of them
/// would settle the same purchase twice.
PlayBilling walletBilling() => _billing ??= PlayBilling(
      gateway: PlayStoreGateway(),
      packs: fetchPlayPacks,
      verify: postPlayVerify,
    );

/// The credit packs the console has, by credit, in the ids the console uses for them.
///
/// They are the fallback for the window in which the store has the products but the site's pack
/// route does not answer: the store still sets the price, and the site still decides the credit at
/// verify time, so a pack listed here can be bought and can still be refused by the site. No price
/// is carried here on purpose - the site owns what a pack is worth, Play owns what it costs, and
/// this table is only the list of ids the store knows.
const List<WalletPack> kDefaultPlayPacks = [
  WalletPack(productId: 'wallet_pack_10', credit: 10, currency: 'EGP'),
  WalletPack(productId: 'wallet_pack_25', credit: 25, currency: 'EGP'),
  WalletPack(productId: 'wallet_pack_50', credit: 50, currency: 'EGP'),
  WalletPack(productId: 'wallet_pack_100', credit: 100, currency: 'EGP'),
  WalletPack(productId: 'wallet_pack_250', credit: 250, currency: 'EGP'),
  WalletPack(productId: 'wallet_pack_500', credit: 500, currency: 'EGP'),
];

/// Test seam: the pack-list read, so the fallback table can be exercised without a site.
///
/// `GET wallet/packs` is the site's own price list: credit, price and currency per pack, with no
/// product id. `feed/wallet/play/products` is the older product list, kept as a second read so an
/// app built before the new route shipped still sees the site's answer rather than the stand-in
/// table.
Future<Map<String, dynamic>> Function() playPacksRequest = () async {
  final packs = await sendAPIRequest('wallet/packs');
  final body = packs['body'];
  final data = body is Map ? body['data'] : null;
  if (data is List && data.isNotEmpty) return packs;
  return await sendAPIRequest('feed/wallet/play/products');
};

/// The packs to offer, from `GET wallet/packs`.
///
/// The site's own list wins whenever it answers: it says what may be credited, so a pack it does
/// not list is never offered. When the route is not there yet the four named packs stand in, and
/// the store still decides what is actually for sale by answering for those ids or not.
Future<List<WalletPack>> fetchPlayPacks() async {
  try {
    final res = await playPacksRequest();
    final listed = packsFromAnswer(res);
    if (listed.isNotEmpty) return listed;
    /* an answer the app can read but that lists nothing is the site saying "nothing for sale" */
    final body = res['body'];
    final data = body is Map ? body['data'] : null;
    if (res['statusCode'] == 200 && data is List) return const [];
    return kDefaultPlayPacks;
  } catch (_) {
    return kDefaultPlayPacks;
  }
}

/// Pulls the pack list out of the site's answer, kept pure so it can be tested without a network.
List<WalletPack> packsFromAnswer(Map response) {
  final body = response['body'];
  final data = body is Map ? body['data'] : null;
  if (data is! List) return const [];
  return data.whereType<Map>().map(WalletPack.fromJson).whereType<WalletPack>().toList();
}

/// `POST feed/wallet/play/verify`: the site checks the token with Google, credits the pack and
/// answers. The app consumes only after this says the wallet was credited.
Future<SiteAnswer> postPlayVerify(Map<String, String> fields) async {
  final res = await sendAPIRequest(
    'feed/wallet/play/verify',
    method: 'POST',
    body: Map<String, dynamic>.from(fields),
  );
  final code = res['statusCode'];
  final body = res['body'];
  return SiteAnswer(
    code is num ? code.toInt() : 0,
    body is Map ? body : const <String, dynamic>{},
  );
}

StreamSubscription<PurchaseOutcome>? _watch;

/// Starts the app-wide purchase watcher and settles whatever Google is still holding for this
/// account: a purchase made before the app was killed, a lost answer, a restart. Called once at
/// start-up; the sheet listens to the same stream while it is open.
void startPlayBilling({void Function(PurchaseOutcome outcome)? onOutcome}) {
  if (!playTopupShipped || !playBillingAvailable()) return;
  final billing = walletBilling();
  _watch ??= billing.handlePurchases().listen((outcome) => onOutcome?.call(outcome));
  unawaited(billing.recover());
}

@visibleForTesting
void resetPlayBillingForTest() {
  _watch?.cancel();
  _watch = null;
  _billing = null;
}
