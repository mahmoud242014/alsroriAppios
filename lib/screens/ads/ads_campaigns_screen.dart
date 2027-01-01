import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../utilities/ads_api.dart';
import '../../widgets/acting_page_bar.dart';
import '../../utilities/functions.dart';
import 'ads_campaign_screen.dart';
import 'ads_dashboard_screen.dart';
import 'ads_create_screen.dart';
import 'ads_wallet_screen.dart';
import '../../widgets/empty_state.dart';

/// Test seam: the campaigns answer. Replaceable in tests.
Future<AdsCampaigns> Function() adsCampaignsLoader = fetchAdsCampaigns;

/// The viewer's campaigns, with the site's own numbers and the site's five states.
///
/// Everything on this screen comes from GET ads/campaigns: the wallet line from `pricing`, the
/// cards from `campaigns[]`. The status filter is local because the site sends every campaign in
/// one answer; nothing is recomputed, and a campaign whose `decline_reason` is set shows it.
class AdsCampaignsScreen extends StatefulWidget {
  const AdsCampaignsScreen({super.key});

  @override
  State<AdsCampaignsScreen> createState() => _AdsCampaignsScreenState();
}

class _AdsCampaignsScreenState extends State<AdsCampaignsScreen> {
  late Future<AdsCampaigns> _future;
  String _filter = 'all';
  int _gen = 0;

  @override
  void initState() {
    super.initState();
    _future = adsCampaignsLoader();
  }

  void _reload() => setState(() {
        _gen++;
        _future = adsCampaignsLoader();
      });

  Future<void> _openCreate() async {
    final made = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => const AdsCreateScreen()));
    if (made == true && mounted) _reload();
  }

  Future<void> _open(Map<String, dynamic> campaign) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => AdsCampaignScreen(campaignId: '${campaign['campaign_id'] ?? ''}', initial: campaign)),
    );
    if (changed == true && mounted) _reload();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('My ad campaigns')),
        actions: [
          IconButton(
            key: const ValueKey('ads-open-dashboard'),
            tooltip: tr('Ad overview'),
            onPressed: () async {
              await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AdsDashboardScreen()));
              if (mounted) _reload();
            },
            icon: const Icon(Icons.insights),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        key: const ValueKey('ads-new-campaign'),
        onPressed: _openCreate,
        icon: const Icon(Icons.add),
        label: Text(tr('New campaign')),
      ),
      body: Column(children: [
        const ActingPageBar(),
        Expanded(child: FutureBuilder<AdsCampaigns>(
        key: ValueKey('ads-campaigns-$_gen'),
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            final e = snap.error;
            final ads = e is AdsException ? e : null;
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text('${ads?.message ?? e}', textAlign: TextAlign.center),
                  const SizedBox(height: 12),
                  if (ads == null || ads.canRetry) FilledButton(onPressed: _reload, child: Text(tr('Try again'))),
                ]),
              ),
            );
          }
          final data = snap.data!;
          final all = data.campaigns;
          final shown = _filter == 'all' ? all : [for (final c in all) if (adsStatusOf(c) == _filter) c];
          final counts = <String, int>{'all': all.length};
          for (final c in all) {
            final s = adsStatusOf(c);
            counts[s] = (counts[s] ?? 0) + 1;
          }
          return RefreshIndicator(
            onRefresh: () async => _reload(),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
              children: [
                _WalletLine(pricing: data.pricing),
                const SizedBox(height: 12),
                /* the four filters wrap onto a second line instead of scrolling: a scrolling row
                   left the last chip cut in half at the screen edge */
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final key in ['all', ...adsStatuses])
                      FilterChip(
                        key: ValueKey('ads-filter-$key'),
                        selected: _filter == key,
                        label: Text('${key == 'all' ? tr('All') : adsStatusLabel(key)} (${counts[key] ?? 0})'),
                        onSelected: (_) => setState(() => _filter = key),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                if (shown.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 48),
                    child: EmptyState(
                      key: const ValueKey('ads-empty'),
                      icon: Icons.campaign_outlined,
                      title: all.isEmpty ? tr('No campaigns yet') : tr('No campaigns in this state'),
                    ),
                  ),
                for (final c in shown)
                  _CampaignCard(campaign: c, symbol: data.pricing.symbol, onTap: () => _open(c)),
                const SizedBox(height: 16),
                Text(
                  tr('Approval and refusal happen on the site. The numbers here are the site\'s own.'),
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                ),
              ],
            ),
          );
        },
        )),
      ]),
    );
  }
}

class _WalletLine extends StatelessWidget {
  final AdsPricing pricing;
  const _WalletLine({required this.pricing});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final balance = pricing.walletFormatted;
    return Container(
      key: const ValueKey('ads-wallet-line'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: scheme.surfaceContainerLow, borderRadius: BorderRadius.circular(16)),
      child: Row(children: [
        Icon(Icons.account_balance_wallet_outlined, color: scheme.primary),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr('Ads balance'), style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
            Text(balance.isEmpty ? '-' : balance, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
          ]),
        ),
        TextButton(
          key: const ValueKey('ads-open-wallet'),
          onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => AdsWalletScreen(pricing: pricing))),
          child: Text(tr('Top up')),
        ),
      ]),
    );
  }
}

class _CampaignCard extends StatelessWidget {
  final Map<String, dynamic> campaign;
  final String symbol;
  final VoidCallback onTap;
  const _CampaignCard({required this.campaign, required this.onTap, this.symbol = ''});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final status = adsStatusOf(campaign);
    final title = decodeHtmlEntities('${campaign['title'] ?? ''}');
    final budget = adsMoney(campaign, 'budget', symbol: symbol);
    final spend = adsMoney(campaign, 'spend', symbol: symbol);
    final reason = '${campaign['decline_reason'] ?? ''}'.trim();
    final dailyPct = adsNum(campaign, 'daily_pct');
    return InkWell(
      key: ValueKey('ads-campaign-${campaign['campaign_id']}'),
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        margin: const EdgeInsets.only(top: 12),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: scheme.surfaceContainerLow, borderRadius: BorderRadius.circular(16)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Text(title.isEmpty ? tr('Untitled campaign') : title,
                  maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(color: adsStatusColor(context, status).withValues(alpha: 0.15), borderRadius: BorderRadius.circular(20)),
              child: Text(adsStatusLabel(status),
                  key: ValueKey('ads-status-${campaign['campaign_id']}'),
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: adsStatusColor(context, status))),
            ),
          ]),
          const SizedBox(height: 8),
          _line(context, tr('Spent'), spend, tr('Budget'), budget),
          _line(context, tr('Available to spend'), adsMoney(campaign, 'remaining', symbol: symbol),
              tr('Views'), '${campaign['views'] ?? 0}'),
          _line(context, tr('Clicks'), '${campaign['clicks'] ?? 0}', tr('CTR'), '${campaign['ctr'] ?? 0}'),
          if (dailyPct != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                /* two figures on one line with one label read as one number: each gets its own */
                Text('${tr('Spent today')}: ${adsMoney(campaign, 'today_spend', symbol: symbol)}'
                    '  ·  ${tr('Daily limit')}: ${adsMoney(campaign, 'daily_limit', symbol: symbol)}',
                    style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                const SizedBox(height: 4),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(value: (dailyPct.clamp(0, 100)) / 100, minHeight: 6),
                ),
              ]),
            ),
          if (status == 'declined' && reason.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('${tr('Reason')}: $reason', style: TextStyle(color: scheme.error, fontSize: 13)),
            ),
          if (status == 'pending')
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(tr('The site\'s team is reviewing this campaign.'), style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
            ),
        ]),
      ),
    );
  }

  Widget _line(BuildContext context, String l1, String v1, String l2, String v2) => Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Row(children: [
          Expanded(child: _pair(context, l1, v1)),
          Expanded(child: _pair(context, l2, v2)),
        ]),
      );

  Widget _pair(BuildContext context, String label, String value) => Row(children: [
        Text('$label: ', style: TextStyle(fontSize: 13, color: Theme.of(context).colorScheme.onSurfaceVariant)),
        Flexible(child: Text(value.isEmpty ? '-' : value, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13))),
      ]);
}
