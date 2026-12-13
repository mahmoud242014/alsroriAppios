import 'dart:ui' as ui;
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../utilities/pay_route.dart';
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
    /* the site's own bank-transfer switch (runtime, from GET feed/wallet); a missing flag counts as off */
    final rc = data['recharge'] is Map ? data['recharge'] as Map : const {};
    final siteBank = _on(rc['bank_enabled']);
    Widget row(String l, String v, {Key? key}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child:
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Flexible(child: Text(l)),
            const SizedBox(width: 8),
            Text(v,
                key: key,
                style: const TextStyle(fontWeight: FontWeight.w700),
                textDirection: ui.TextDirection.ltr)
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
            row(tr('Financial 8-Digit PIN'),
                pinSet ? tr('Active') : tr('Not Set'),
                key: const Key('wallet_pin_status')),
            if (!pinSet)
              Text(tr('Set up an 8-digit PIN to secure transfers & payments'),
                  style: const TextStyle(color: Colors.grey)),
            if (pending)
              Text(tr('A PIN reset request is waiting for review.'),
                  key: const Key('pin_reset_pending'),
                  style: const TextStyle(color: Colors.grey)),
            if (wd.isNotEmpty)
              row(tr('Min Withdrawal:'), _s(wd['min_formatted']),
                  key: const Key('wallet_min_withdraw')),
            if (transfer.isNotEmpty)
              row(tr('Max Transfer:'),
                  maxT > 0 ? _s(transfer['max_formatted']) : tr('Unlimited'),
                  key: const Key('wallet_max_transfer')),
          ]),
        ),
      ),
      Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 4),
          child: Text(tr('Wallet Services & Sources'),
              style: const TextStyle(fontWeight: FontWeight.w700))),
      /* Android buys balance through Play and through nothing else; the bank route is compiled out
         of that build below, so this is the only way the tile can appear there */
      if (playBillingAvailable())
        ListTile(
          key: const Key('svc_play_topup'),
          leading: const Icon(Icons.play_circle_outline),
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
         and the bank route must leave no screen, route or wording behind */
      if (kBankTopupEnabled)
        ListTile(
          key: const Key('svc_recharge'),
          leading: const Icon(Icons.add_circle_outline),
          title: Text(tr('Recharge Wallet')),
          subtitle: Text(!siteBank
              ? tr('Wallet recharge is not available on Alsrori right now.')
              : capBlocked('topup_bank')
                  ? tr('Temporarily unavailable in the app.')
                  : tr('Deposit by bank transfer with a receipt')),
          trailing: !siteBank || capBlocked('topup_bank')
              ? null
              : const Icon(Icons.chevron_right),
          onTap: !siteBank || capBlocked('topup_bank')
              ? null
              : () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => RechargeBankScreen(
                      recharge: data['recharge'] is Map
                          ? data['recharge'] as Map
                          : const {},
                      balanceLabel: _s(data['balance_formatted'])))),
        ),
      if (_on(wd['enabled']))
        ListTile(
          key: const Key('svc_withdraw'),
          leading: const Icon(Icons.payments_outlined),
          title: Text(tr('Withdraw Funds')),
          subtitle: Text(capBlocked('withdraw')
              ? tr('Temporarily unavailable in the app.')
              : tr('Request a payout')),
          trailing:
              capBlocked('withdraw') ? null : const Icon(Icons.chevron_right),
          onTap: capBlocked('withdraw')
              ? null
              : () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => WithdrawScreen(
                      points: false,
                      withdraw: wd,
                      available: data['balance'] is num
                          ? (data['balance'] as num).toDouble()
                          : 0,
                      moneyLabel: _s(data['balance_formatted'])))),
        ),
      if (pinSet)
        ListTile(
          key: const Key('svc_pin_reset'),
          leading: const Icon(Icons.lock_reset),
          title: Text(tr('Forgot your wallet PIN?')),
          subtitle: Text(pending
              ? tr('A PIN reset request is waiting for review.')
              : (capBlocked('pin_reset')
                  ? tr('Temporarily unavailable in the app.')
                  : tr('Send a request with your ID'))),
          trailing: capBlocked('pin_reset') || pending
              ? null
              : const Icon(Icons.chevron_right),
          onTap: capBlocked('pin_reset') || pending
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
            trailing: Text(_s(s['balance_formatted']),
                textDirection: ui.TextDirection.ltr,
                style: const TextStyle(fontWeight: FontWeight.w700)),
          ),
    ]);
  }
}
