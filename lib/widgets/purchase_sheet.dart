import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../utilities/functions.dart' show getGUID;
import '../utilities/packages_api.dart' show SubscribeOutcome, balanceAfterText;
import 'gift_pin_prompt.dart' show showGiftPinPrompt;

/// What one purchase is for, in the words the confirmation shows.
class PurchaseAsk {
  /// What the viewer is buying: a movie title, a profile name, "this post".
  final String itemName;

  /// The row's own label: "Movie", "Subscription", "Paid content".
  final String itemLabel;

  final String priceFormatted;
  final String balanceFormatted;
  final num balance;
  final num price;

  const PurchaseAsk({
    required this.itemName,
    required this.itemLabel,
    this.priceFormatted = '',
    this.balanceFormatted = '',
    this.balance = 0,
    this.price = 0,
  });
}

/// How the attempt ended. `cancelled` means the viewer closed the PIN sheet or the confirmation,
/// so nothing was sent and nothing changed.
class PurchaseResult {
  final bool ok;
  final bool cancelled;
  final SubscribeOutcome outcome;

  /// The site's `data` from a successful call, as it sent it. For a paid post that is the content
  /// itself (`paid_text`, `paid_image`, `is_paid_locked: false`), so the card never has to refetch.
  final Map<String, dynamic> data;

  const PurchaseResult({
    this.ok = false,
    this.cancelled = false,
    this.outcome = const SubscribeOutcome(),
    this.data = const {},
  });

  const PurchaseResult.cancelled()
      : ok = false,
        cancelled = true,
        outcome = const SubscribeOutcome(),
        data = const {};
}

/// The wallet purchase the packages screen already does, in one place: the PIN, then what it
/// costs and what the wallet holds afterwards, then one signed call with a fresh event id.
///
/// The app never decides a price and never decides that a payment went through: [send] returns
/// the site's own answer and [SubscribeOutcome.read] reads it, the same reader the packages
/// route uses.
Future<PurchaseResult> runWalletPurchase(
  BuildContext context, {
  required PurchaseAsk ask,
  required Future<Map<String, dynamic>> Function(String pin, String eventId) send,
}) async {
  for (var attempt = 0; attempt < 3; attempt++) {
    final pin = await showGiftPinPrompt(
      context,
      title: '${tr('Wallet PIN for')} ${ask.itemName}',
      submitLabel: tr('Pay'),
      explainer: tr('Enter your wallet PIN to pay from your wallet.'),
    );
    if (pin == null || pin.isEmpty) return const PurchaseResult.cancelled();
    if (!context.mounted) return const PurchaseResult.cancelled();

    final sure = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        key: const ValueKey('purchase_confirm'),
        title: Text(tr('Confirm the purchase')),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${tr(ask.itemLabel)}: ${ask.itemName}'),
          /* a row the site did not price is left out rather than shown empty */
          if (ask.priceFormatted.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text('${tr('Price')}: ${ask.priceFormatted}'),
          ],
          if (ask.balanceFormatted.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text('${tr('Balance now')}: ${ask.balanceFormatted}'),
            const SizedBox(height: 6),
            Text('${tr('Balance after')}: '
                '${balanceAfterText(balanceFormatted: ask.balanceFormatted, balance: ask.balance, price: ask.price)}'),
          ],
        ]),
        actions: [
          TextButton(
              key: const ValueKey('purchase_confirm_no'),
              onPressed: () => Navigator.pop(c, false),
              child: Text(tr('Cancel'))),
          FilledButton(
              key: const ValueKey('purchase_confirm_yes'),
              onPressed: () => Navigator.pop(c, true),
              child: Text(tr('Pay'))),
        ],
      ),
    );
    if (sure != true || !context.mounted) return const PurchaseResult.cancelled();

    /* one key per attempt: the same key on a retry of this same attempt cannot charge twice */
    final eventId = getGUID();
    SubscribeOutcome outcome;
    var data = const <String, dynamic>{};
    try {
      final raw = await send(pin, eventId);
      outcome = SubscribeOutcome.read(raw);
      final body = raw['body'];
      if (body is Map && body['data'] is Map) data = Map<String, dynamic>.from(body['data'] as Map);
    } catch (_) {
      outcome = const SubscribeOutcome();
    }
    if (outcome.ok) return PurchaseResult(ok: true, outcome: outcome, data: data);
    if (outcome.asksForPinAgain && context.mounted) {
      /* the site refused the PIN, not the purchase: ask for it again, nothing was charged */
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(outcome.message.isEmpty ? tr('The wallet PIN is wrong.') : outcome.message)));
      continue;
    }
    return PurchaseResult(outcome: outcome);
  }
  return const PurchaseResult();
}

/// The sentence a refused purchase shows: the site's own when it sent one.
String purchaseRefusalText(SubscribeOutcome outcome) {
  if (outcome.message.isNotEmpty) return outcome.message;
  if (outcome.needsPinSetup) return tr('Set your wallet PIN first');
  if (outcome.needsBalance) return tr('Your wallet balance is not enough.');
  return tr('The purchase did not go through.');
}
