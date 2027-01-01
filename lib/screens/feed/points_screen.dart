import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../utilities/functions.dart';
import '../../utilities/money_text.dart';
import 'explore_screen.dart' show walletProvider, walletLocalTime;
import 'ad_campaign_screens.dart' show defaultAdsPost, capBlocked;
import 'wallet_money_screens.dart' show WithdrawScreen;
import 'wallet_actions.dart' show convertToWallet, fmtMoney;
import '../../utilities/pay_route.dart';
import '../../widgets/empty_state.dart';

/// The site's settings/points page, from GET feed/points.
final pointsProvider = FutureProvider.autoDispose<Map<String, dynamic>>((ref) async {
  final r = await sendAPIRequest('feed/points');
  if (r['statusCode'] != 200) throw 'error';
  return Map<String, dynamic>.from(r['body']['data'] as Map);
});

String _s(dynamic v) => v == null ? '' : v.toString();
double _n(dynamic v) => v is num ? v.toDouble() : (double.tryParse(_s(v)) ?? 0);
bool _on(dynamic v) => v == true || v == 1 || v == '1';
String plainNum(double v) => v == v.roundToDouble() ? v.round().toString() : v.toString();

const _ruleLabels = {
  'post': 'For creating a new post',
  'post_view': 'For each post view',
  'post_comment': 'For any comment on your post',
  'post_reaction': 'For any reaction on your post',
  'comment': 'For commenting any post',
  'reaction': 'For reacting on any post',
  'follow': 'For each follower you got',
  'referred': 'For referring user',
};

/// Label of a points transaction, same wording as the site's list.
String pointsNodeLabel(String type, bool added) {
  const m = {
    'post': 'Added Post',
    'post_view': 'Post View',
    'post_comment': 'Received Comment',
    'post_reaction': 'Received Reaction',
    'comment': 'Added Comment',
    'posts_reactions': 'Added Post Reaction',
    'posts_photos_reactions': 'Added Post Photo Reaction',
    'posts_comments_reactions': 'Added Comment Reaction',
    'follow': 'Followed',
    'referred': 'Referred User',
  };
  if (type == 'gift') return tr(added ? 'Received Gift' : 'Sent Gift');
  return tr(m[type] ?? 'Transaction');
}

class PointsScreen extends ConsumerWidget {
  const PointsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(pointsProvider);
    return Scaffold(
      appBar: AppBar(title: Text(tr('Points'))),
      body: RefreshIndicator(
        onRefresh: () async => ref.refresh(pointsProvider.future),
        child: async.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, __) => ListView(children: [
            const SizedBox(height: 120),
            Center(child: Text(tr('Could not load'))),
            Center(child: TextButton(onPressed: () => ref.invalidate(pointsProvider), child: Text(tr('Retry')))),
          ]),
          data: (d) => PointsBody(data: d, onChanged: () {
            ref.invalidate(pointsProvider);
            ref.invalidate(walletProvider);
          }),
        ),
      ),
    );
  }
}

class PointsBody extends ConsumerWidget {
  final Map<String, dynamic> data;
  final VoidCallback onChanged;
  const PointsBody({super.key, required this.data, required this.onChanged});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ppc = _n(data['points_per_currency']);
    final rules = (data['rules'] as List? ?? const []).whereType<Map>().toList();
    final tx = (data['transactions'] as List? ?? const []).whereType<Map>().toList();
    final wd = data['withdraw'] is Map ? data['withdraw'] as Map : const {};
    final wds = (data['withdrawals'] as List? ?? const []).whereType<Map>().toList();
    final money = _s(data['money_value_formatted']);
    return ListView(padding: const EdgeInsets.all(16), children: [
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr('Points System'), style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            if (ppc > 0) Text('${tr('Each')} ${plainNum(ppc)} ${tr('points equal')} ${fmtMoney(money, 1)}'),
            Text('${tr('Your daily points limit is')} ${plainNum(_n(data['daily_limit']))}', key: const Key('points_limit')),
            Text('${tr('Remaining today')}: ${plainNum(_n(data['remaining_today']))}', key: const Key('points_remaining')),
            Text(tr('Your daily points limit will be reset after 24 hours from your last valid earned action'), style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
          ]),
        ),
      ),
      for (final r in rules)
        ListTile(
          key: Key('rule_${_s(r['key'])}'),
          dense: true,
          title: Text(tr(_ruleLabels[_s(r['key'])] ?? _s(r['key']))),
          trailing: Text('${plainNum(_n(r['points']))} ${tr('Points')}', textDirection: ui.TextDirection.ltr),
        ),
      const SizedBox(height: 8),
      Card(
        child: Column(children: [
          ListTile(title: Text(tr('Points Balance')), trailing: Text('${plainNum(_n(data['points']))} ${tr('Points')}', key: const Key('points_balance'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800), textDirection: ui.TextDirection.ltr)),
          if (money.isNotEmpty) ListTile(title: Text(tr('Points Money Balance')), trailing: Text(moneyIsolated(money), key: const Key('points_money'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800))),
        ]),
      ),
      if (_on(data['transfer_to_wallet']) && ppc > 0)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: FilledButton.icon(
            key: const Key('points_to_wallet'),
            icon: const Icon(Icons.account_balance_wallet_outlined),
            label: Text(tr('Add to wallet')),
            onPressed: () async {
              final w = await ref.read(walletProvider.future);
              final srcs = (w['convert_sources'] as List? ?? const []).whereType<Map>().where((s) => _s(s['source']) == 'points');
              if (srcs.isEmpty || !context.mounted) return;
              final ok = await convertToWallet(context, srcs.first, defaultAdsPost, pinSet: _on(w['pin_set']));
              if (ok == true) onChanged();
            },
          ),
        ),
      if (kWalletTransferEnabled && _on(wd['enabled']))
        ListTile(
          key: const Key('points_withdraw_note'),
          leading: const Icon(Icons.info_outline),
          title: Text('${tr('The minimum withdrawal request amount is')} ${_s(wd['min_formatted'])}'),
          subtitle: Text(capBlocked('points_withdraw') ? tr('Temporarily unavailable in the app.') : tr('Request a payout')),
          trailing: capBlocked('points_withdraw') ? null : const Icon(Icons.chevron_right),
          onTap: capBlocked('points_withdraw')
              ? null
              : () async {
                  final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(
                      builder: (_) => WithdrawScreen(
                            points: true,
                            withdraw: wd,
                            available: data['money_value'] is num ? (data['money_value'] as num).toDouble() : 0,
                            moneyLabel: _s(data['money_value_formatted']),
                            pointsPerUnit: data['points_per_currency'] is num ? (data['points_per_currency'] as num).toDouble() : 0,
                          )));
                  if (ok == true) onChanged();
                },
        ),
      if (wds.isNotEmpty) ...[
        Padding(padding: const EdgeInsets.only(top: 12, bottom: 4), child: Text(tr('Withdrawal History'), style: const TextStyle(fontWeight: FontWeight.w700))),
        for (final w in wds)
          ListTile(
            dense: true,
            title: Text('${_s(w['amount_formatted'])} · ${_s(w['method'])}'),
            subtitle: Text(walletLocalTime(_s(w['time'])), textDirection: ui.TextDirection.ltr, textAlign: TextAlign.start),
            trailing: Text(_s(w['status']) == '1' ? tr('Approved') : (_s(w['status']) == '-1' ? tr('Rejected') : tr('Pending'))),
          ),
      ],
      Padding(padding: const EdgeInsets.only(top: 12, bottom: 4), child: Text(tr('Points Transactions'), style: const TextStyle(fontWeight: FontWeight.w700))),
      if (tx.isEmpty)
        EmptyState(
            key: const Key('points_empty'),
            icon: Icons.stars_outlined,
            title: tr('Nothing here yet')),
      for (final t in tx)
        ListTile(
          dense: true,
          leading: Icon(_on(t['is_added']) ? Icons.arrow_circle_up : Icons.arrow_circle_down, color: _on(t['is_added']) ? Colors.green : Colors.redAccent),
          title: Text(pointsNodeLabel(_s(t['node_type']), _on(t['is_added']))),
          subtitle: Text(walletLocalTime(_s(t['time'])), textDirection: ui.TextDirection.ltr, textAlign: TextAlign.start),
          trailing: Text('${_on(t['is_added']) ? '+' : '-'}${plainNum(_n(t['points']))}', textDirection: ui.TextDirection.ltr),
        ),
    ]);
  }
}
