import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../utilities/play_billing.dart';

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
        _problem = outcome.problem ?? tr('Could not confirm the purchase');
      }
    });
    if (outcome.ok && widget.onCredited != null) widget.onCredited!(outcome.balance);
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
          Text(tr('Buy wallet balance'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text(tr('Balance is added through Google Play'),
              style: const TextStyle(fontSize: 12, color: Colors.grey)),
          const SizedBox(height: 12),
          if (offers == null && _problem == null)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Center(child: CircularProgressIndicator(key: Key('play_packs_loading'))),
            ),
          if (_problem != null) ...[
            Text(_problem!, key: const Key('play_packs_problem'), style: const TextStyle(color: Colors.red)),
            const SizedBox(height: 8),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                key: const Key('play_packs_retry'),
                onPressed: () {
                  setState(() => _problem = null);
                  _load();
                },
                child: Text(tr('Try again')),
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
                /* what the person gets, then what it costs. Play's own product title often says the
                   same thing as the credit, so it is shown once rather than twice */
                final credit = '${offer.pack.credit} ${offer.pack.currency}';
                final title = offer.title.trim().isEmpty ? credit : offer.title.trim();
                return ListTile(
                  key: Key('play_pack_${offer.pack.productId}'),
                  title: Text(title),
                  subtitle: title == credit ? null : Text(credit),
                  trailing: _busyProduct == offer.pack.productId
                      ? const SizedBox(
                          width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : Text(offer.price, style: const TextStyle(fontWeight: FontWeight.w700)),
                  onTap: _busyProduct == null ? () => _buy(offer) : null,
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
