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

/// The packs the site is willing to credit, from `GET feed/wallet/play/products`.
///
/// An empty list on any answer the app cannot read: a pack that is not listed is never offered, so
/// a broken read means "nothing for sale" rather than a button that fails at the last step.
Future<List<WalletPack>> fetchPlayPacks() async {
  try {
    final res = await sendAPIRequest('feed/wallet/play/products');
    return packsFromAnswer(res);
  } catch (_) {
    return const [];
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
