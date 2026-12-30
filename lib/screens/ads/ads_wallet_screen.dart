import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../utilities/ads_api.dart';

/// The ads balance and the site's own prices for it.
///
/// Every line here is a string or a number the site sent with GET ads/campaigns (`pricing`); the
/// screen adds nothing to it. Paying in is not built in the app, so the button goes to the app's
/// wallet rather than pretending to top up here.
class AdsWalletScreen extends StatelessWidget {
  final AdsPricing? pricing;
  const AdsWalletScreen({super.key, this.pricing});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final p = pricing;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Ads balance'))),
      body: p == null
          ? const Center(child: Text('—'))
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
              children: [
                Container(
                  key: const ValueKey('ads-wallet-balance'),
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(color: scheme.primaryContainer, borderRadius: BorderRadius.circular(20)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(tr('Available for ads'), style: TextStyle(fontSize: 12, color: scheme.onPrimaryContainer)),
                    const SizedBox(height: 6),
                    /* One line, sized to the card: the figure is drawn in the screen's own
                       right-to-left run (the site's order, amount then «ج.م»), and a long balance
                       shrinks instead of breaking the card into a column of single letters. */
                    Text(p.walletFormatted.isEmpty ? '-' : p.walletFormatted,
                        key: const ValueKey('ads-wallet-amount'),
                        maxLines: 2,
                        style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold, color: scheme.onPrimaryContainer)),
                    if (!p.walletEnabled)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(tr('The wallet is not open for ads on this account yet.'),
                            style: TextStyle(fontSize: 12, color: scheme.onPrimaryContainer)),
                      ),
                  ]),
                ),
                const SizedBox(height: 20),
                Text(tr('Prices'), style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                _row(context, tr('Per click'), p.perClickFormatted),
                _row(context, tr('Per view'), p.perViewFormatted),
                _row(context, tr('Per 1000 clicks'), p.cpmClickFormatted),
                _row(context, tr('Per 1000 views'), p.cpmViewFormatted),
                _row(context, tr('Smallest budget'), p.minBudgetFormatted),
                const SizedBox(height: 20),
                Text(tr('How the money works'), style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                Text(
                  tr('The site holds the campaign\'s budget when you create it and returns whatever is left when it stops or is deleted. The app never moves money by itself.'),
                  style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
                ),
                const SizedBox(height: 20),
                if (p.approvalRequired)
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(color: scheme.surfaceContainerLow, borderRadius: BorderRadius.circular(16)),
                    child: Row(children: [
                      Icon(Icons.info_outline, color: scheme.primary),
                      const SizedBox(width: 10),
                      Expanded(child: Text(tr('New campaigns wait for the site\'s review before they run.'), style: const TextStyle(fontSize: 13))),
                    ]),
                  ),
                if (p.holdEnabled)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(tr('The budget is held from your balance, not charged at once.'),
                        style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                  ),
              ],
            ),
    );
  }

  Widget _row(BuildContext context, String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          Expanded(child: Text(label, style: TextStyle(fontSize: 14, color: Theme.of(context).colorScheme.onSurfaceVariant))),
          Flexible(
            child: Text(value.isEmpty ? '-' : value,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.end,
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
          ),
        ]),
      );
}
