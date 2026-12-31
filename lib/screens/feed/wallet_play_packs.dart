import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../utilities/money_text.dart';
import '../../utilities/play_billing.dart';

/// The number inside a store's price string, so the screen can tell whether the credit it is about
/// to show says anything the price does not. Handles Arabic-Indic digits and the Arabic decimal
/// separator, because Play localises the string and an Arabic phone gets "٥٠٫٠٠ ج.م".
num? amountInPrice(String price) {
  const arabic = '٠١٢٣٤٥٦٧٨٩';
  const persian = '۰۱۲۳۴۵۶۷۸۹';
  final buf = StringBuffer();
  for (final rune in price.runes) {
    final ch = String.fromCharCode(rune);
    final ai = arabic.indexOf(ch);
    final pi = persian.indexOf(ch);
    if (ai >= 0) {
      buf.write(ai);
    } else if (pi >= 0) {
      buf.write(pi);
    } else if (ch == '٫') {
      buf.write('.');
    } else if (ch == ',') {
      buf.write(',');
    } else if (RegExp(r'[0-9.]').hasMatch(ch)) {
      buf.write(ch);
    }
  }
  /* the first number in the string, without a trailing separator or the currency's own dot */
  final match = RegExp(r'[0-9][0-9.,]*').firstMatch(buf.toString());
  if (match == null) return null;
  var text = match.group(0)!.replaceAll(RegExp(r'[.,]+$'), '');
  final hasDot = text.contains('.');
  final hasComma = text.contains(',');
  if (hasDot && hasComma) {
    text = text.replaceAll(',', ''); /* 1,250.50: the comma groups thousands */
  } else if (hasComma) {
    text = text.replaceAll(',', '.'); /* 500,00: the comma is the decimal */
  }
  return num.tryParse(text);
}

/// Buying wallet balance on Android: the packs the site lists, at the prices Play charges.
///
/// This screen never says what a pack is worth in money terms of its own: the price is Play's
/// string and the credit is the site's number, both shown as they arrive. A purchase is confirmed
/// by the site before anything is consumed, so the screen can say "added" only when the site did.
class WalletPlayPacksSheet extends StatefulWidget {
  final PlayBilling billing;
  final void Function(String balance)? onCredited;
  const WalletPlayPacksSheet({super.key, required this.billing, this.onCredited});

  @override
  State<WalletPlayPacksSheet> createState() => _WalletPlayPacksSheetState();
}

class _WalletPlayPacksSheetState extends State<WalletPlayPacksSheet> {
  List<PackOffer>? _offers;
  String? _problem;
  String? _note;
  String? _busyProduct;
  PurchaseOutcome? _last;

  /// A purchase that reached Google and has not been settled yet. While one exists the packs are
  /// not tappable: a second tap would ask Google for a second purchase on top of a paid one, which
  /// is the only place in this flow where a wrong tap costs money twice. Retry or close is all the
  /// sheet offers until it resolves.
  bool get _unresolved => _last != null && _last!.token.isNotEmpty && !_last!.ok;
  StreamSubscription<PurchaseOutcome>? _sub;

  @override
  void initState() {
    super.initState();
    _sub = widget.billing.handlePurchases().listen(_onOutcome);
    _load();
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _offers = null;
      _problem = null;
    });
    try {
      final offers = await widget.billing.offers();
      if (!mounted) return;
      setState(() => _offers = offers);
    } catch (e) {
      if (!mounted) return;
      setState(() => _problem = tr('Google Play is not available on this device.'));
    }
  }

  void _onOutcome(PurchaseOutcome outcome) {
    if (!mounted) return;
    setState(() {
      _busyProduct = null;
      if (outcome.ok) {
        _note = outcome.alreadyCredited
            ? tr('This purchase was already added to your wallet.')
            : tr('Added to your wallet.');
      } else {
        _note = null;
        _last = outcome;
        _problem = outcome.problem ?? tr('Could not confirm the purchase');
      }
    });
    if (outcome.ok && widget.onCredited != null) widget.onCredited!(outcome.balance);
  }

  Future<void> _retryPurchase() async {
    final last = _last;
    if (last == null || last.token.isEmpty) return;
    setState(() {
      _busyProduct = last.productId;
      _problem = null;
    });
    final outcome = await widget.billing.settle(BillingPurchase(
      productId: last.productId,
      token: last.token,
    ));
    _onOutcome(outcome);
  }

  Future<void> _buy(PackOffer offer) async {
    setState(() {
      _busyProduct = offer.pack.productId;
      _problem = null;
      _note = null;
    });
    final started = await widget.billing.start(offer);
    if (!started && mounted) {
      setState(() {
        _busyProduct = null;
        _problem = tr('Could not confirm the purchase');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final offers = _offers;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(tr('Wallet top-up'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text(tr('Balance is added through Google Play'),
              style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
          const SizedBox(height: 12),
          if (offers == null && _problem == null)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Center(child: CircularProgressIndicator(key: Key('play_packs_loading'))),
            ),
          if (_problem != null) ...[
            Text(_problem!,
                key: const Key('play_packs_problem'),
                style: TextStyle(color: Theme.of(context).colorScheme.error)),
            const SizedBox(height: 8),
            Align(
              alignment: AlignmentDirectional.centerStart,
              /* a purchase that reached Google but not the site is retried with the same token: a
                 second purchase would be a second charge. Anything else just re-reads the packs. */
              child: _last != null && _last!.retryable && _last!.token.isNotEmpty
                  ? TextButton(
                      key: const Key('play_packs_retry_purchase'),
                      onPressed: _retryPurchase,
                      child: Text(tr('Try again')),
                    )
                  : TextButton(
                      key: const Key('play_packs_retry'),
                      onPressed: () {
                        setState(() {
                          _problem = null;
                          _last = null;
                        });
                        _load();
                      },
                      child: Text(_last == null ? tr('Try again') : tr('Close')),
                    ),
            ),
          ],
          if (offers != null && offers.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Text(tr('No packs are available right now.'), key: const Key('play_packs_empty')),
            ),
          if (offers != null)
            for (final offer in offers)
              Builder(builder: (context) {
                /* The name is Play's own product title («شحن 50 رصيد»), because that is what the
                   store lists and what the person sees on the purchase sheet; the amount on the
                   right is Play's price, which is what they pay. The site's credit is a second,
                   smaller line only when it differs from that price - with Play's Egypt prices
                   currently above the credit, every row shows both numbers, and they are two
                   genuinely different numbers, not the same one twice. */
                final differs = amountInPrice(offer.price) != offer.pack.credit;
                final locked = _busyProduct != null || _unresolved || !offer.available;
                return ListTile(
                  key: Key('play_pack_${offer.pack.productId}'),
                  enabled: !locked,
                  /* a pack the store cannot sell has no store title and no price: the row is
                     named by its credit instead, so it never appears as a nameless line */
                  title: Text(
                      offer.title.isNotEmpty
                          ? offer.title
                          : (offer.available
                              ? offer.price
                              : moneyAmount('${offer.pack.credit.toStringAsFixed(2)}',
                                  currency: offer.pack.currency)),
                      key: Key('play_title_${offer.pack.productId}'),
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: differs && offer.available
                      ? Text(moneyAmount('${offer.pack.credit.toStringAsFixed(2)}',
                          currency: offer.pack.currency),
                          key: Key('play_credit_${offer.pack.productId}'),
                          style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant))
                      : null,
                  trailing: _busyProduct == offer.pack.productId
                      ? const SizedBox(
                          width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : Text(offer.available ? offer.price : tr('Not available'),
                          key: Key('play_price_${offer.pack.productId}'),
                          style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: offer.available ? null : Colors.grey)),
                  onTap: locked ? null : () => _buy(offer),
                );
              }),
          if (_note != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_note!, key: const Key('play_packs_note'), style: const TextStyle(color: Colors.green)),
            ),
          const SizedBox(height: 8),
        ]),
      ),
    );
  }
}
