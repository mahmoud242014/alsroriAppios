import 'dart:ui' as ui;
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../utilities/pay_route.dart';
import '../../utilities/money_text.dart';
import '../../utilities/play_billing_setup.dart';
import 'wallet_play_packs.dart';

import 'ad_campaign_screens.dart' show capBlocked;
import 'affiliates_screen.dart';
import 'points_screen.dart';
import 'wallet_money_screens.dart';
import 'wallet_actions.dart' show walletSourceLabel;

String _s(dynamic v) => v == null ? '' : v.toString();
bool _on(dynamic v) => v == true || v == 1 || v == '1';

/// The site's wallet page header: security status, limits and the services list.
/// Everything comes from GET feed/wallet for the signed-in account. Send money, PIN and
/// moving balances into the wallet live in WalletActions; this lists the rest and says
/// plainly which ones the app cannot do yet.
class WalletOverview extends StatelessWidget {
  final Map<String, dynamic> data;
  /// Called after the PIN request screen closes, so the wallet is re-read (GET only) and the
  /// pending tile shows what the site now says, including after an "already pending" refusal.
  final VoidCallback? onChanged;
  const WalletOverview({super.key, required this.data, this.onChanged});

  @override
  Widget build(BuildContext context) {
    final transfer =
        data['transfer'] is Map ? data['transfer'] as Map : const {};
    final wd = data['withdraw'] is Map ? data['withdraw'] as Map : const {};
    final pinSet = _on(data['pin_set']);
    final maxT =
        transfer['max'] is num ? (transfer['max'] as num).toDouble() : 0.0;
    final sources = (data['convert_sources'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    final pending = _on(data['pin_reset_pending']);
    /* the site's own currency, learned from the balance it printed: every screen that formats a
       price reads it from there instead of carrying a symbol of its own */
    if (_s(data['balance_formatted']).isNotEmpty) {
      MoneyFormat.learn(_s(data['balance_formatted']));
    }
    /* the site's own bank-transfer switch (runtime, from GET feed/wallet); a missing flag counts as off */
    final rc = data['recharge'] is Map ? data['recharge'] as Map : const {};
    final siteBank = _on(rc['bank_enabled']);
    Widget row(String l, String v, {Key? key, bool money = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child:
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Flexible(child: Text(l)),
            const SizedBox(width: 8),
            Text(v,
                key: key,
                style: const TextStyle(fontWeight: FontWeight.w700),
                /* a money run keeps the site's direction: in right-to-left the symbol lands on
                   the left of the digits, which is how the site prints it */
                textDirection:
                    money ? ui.TextDirection.rtl : ui.TextDirection.ltr)
          ]),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr('Wallet Security'),
                style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            /* one name for one thing: every other line in this bundle calls it الرقم السري
               للمحفظة, and the button under this card said exactly that */
            row(tr('8-digit wallet PIN'),
                pinSet ? tr('Active') : tr('Not Set'),
                key: const Key('wallet_pin_status')),
            if (!pinSet)
              Text(tr('Set up an 8-digit PIN to secure transfers & payments'),
                  style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
            if (pending)
              Text(tr('A PIN reset request is waiting for review.'),
                  key: const Key('pin_reset_pending'),
                  style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
            if (kWalletTransferEnabled && wd.isNotEmpty)
              row(tr('Min Withdrawal:'), moneyIsolated(_s(wd['min_formatted'])),
                  key: const Key('wallet_min_withdraw'), money: true),
            if (kWalletTransferEnabled && transfer.isNotEmpty)
              row(tr('Max Transfer:'),
                  maxT > 0 ? moneyIsolated(_s(transfer['max_formatted'])) : tr('Unlimited'),
                  key: const Key('wallet_max_transfer'), money: maxT > 0),
          ]),
        ),
      ),
      Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 4),
          child: Text(tr('Wallet Services & Sources'),
              style: const TextStyle(fontWeight: FontWeight.w700))),
      /* Android buys balance through Play and through nothing else; the bank route is compiled out
         of that build below, so this is the only way the tile can appear there */
      if (playTopupShipped && playBillingAvailable())
        ListTile(
          key: const Key('svc_play_topup'),
          leading: const Icon(Icons.add_card),
          title: Text(tr('Buy wallet balance')),
          subtitle: Text(tr('Through Google Play')),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => showModalBottomSheet<void>(
            context: context,
            isScrollControlled: true,
            builder: (_) => WalletPlayPacksSheet(
              billing: walletBilling(),
              /* the balance changed, so the wallet is re-read (GET only) when the sheet closes */
              onCredited: (_) => onChanged?.call(),
            ),
          ),
        ),
      /* compiled out of the Android build: Play Billing is the only way balance is bought there,
         and the bank route must leave no screen, route or wording behind.

         A service is drawn only when it can act. A row that exists to say it does nothing in the app
         is a dead end in his own language on his own screen, so when the site closes a capability
         the row is absent, not apologetic, and comes back when the capability does. */
      if (kBankTopupEnabled && siteBank && !capBlocked('topup_bank'))
        ListTile(
          key: const Key('svc_recharge'),
          leading: const Icon(Icons.add_circle_outline),
          title: Text(tr('Recharge Wallet')),
          subtitle: Text(tr('Deposit by bank transfer with a receipt')),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => RechargeBankScreen(
                  recharge: data['recharge'] is Map
                      ? data['recharge'] as Map
                      : const {},
                  balanceLabel: _s(data['balance_formatted'])))),
        ),
      if (kWalletTransferEnabled && _on(wd['enabled']) && !capBlocked('withdraw'))
        ListTile(
          key: const Key('svc_withdraw'),
          leading: const Icon(Icons.payments_outlined),
          title: Text(tr('Withdraw Funds')),
          subtitle: Text(tr('Request a payout')),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => WithdrawScreen(
                  points: false,
                  withdraw: wd,
                  available: data['balance'] is num
                      ? (data['balance'] as num).toDouble()
                      : 0,
                  moneyLabel: _s(data['balance_formatted'])))),
        ),
      /* a request already waiting for review is worth showing even though it cannot be tapped:
         it is a status, not an apology. A closed capability draws nothing. */
      if (pinSet && (pending || !capBlocked('pin_reset')))
        ListTile(
          key: const Key('svc_pin_reset'),
          leading: const Icon(Icons.lock_reset),
          title: Text(tr('Forgot your wallet PIN?')),
          subtitle: Text(pending
              ? tr('A PIN reset request is waiting for review.')
              : tr('Send a request with your ID')),
          trailing: pending ? null : const Icon(Icons.chevron_right),
          onTap: pending
              ? null
              : () => Navigator.of(context)
                  .push(MaterialPageRoute(
                      builder: (_) => const PinResetRequestScreen()))
                  .then((_) => onChanged?.call()),
        ),
      if (_on(data['points_enabled']))
        ListTile(
          key: const Key('svc_points'),
          leading: const Icon(Icons.stars_outlined),
          title: Text(tr('Points')),
          subtitle:
              Text(tr('Earning rules, daily limit, history and conversion')),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context)
              .push(MaterialPageRoute(builder: (_) => const PointsScreen())),
        ),
      if (_on(data['affiliates_enabled']))
        ListTile(
          key: const Key('svc_affiliates_screen'),
          leading: const Icon(Icons.volunteer_activism_outlined),
          title: Text(tr('Affiliates')),
          subtitle: Text(tr('Your link, balance and the people you referred')),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const AffiliatesScreen())),
        ),
      for (final s in sources)
        if (_s(s['source']) != 'points')
          ListTile(
            key: Key('svc_${_s(s['source'])}'),
            leading: const Icon(Icons.savings_outlined),
            title: Text(walletSourceLabel(_s(s['source']))),
            trailing: Text(moneyIsolated(_s(s['balance_formatted'])),
                textDirection: ui.TextDirection.ltr,
                style: const TextStyle(fontWeight: FontWeight.w700)),
          ),
    ]);
  }
}
