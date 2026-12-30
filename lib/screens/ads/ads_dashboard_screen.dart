import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../utilities/ads_api.dart';
import '../../utilities/functions.dart';
import 'ads_campaign_screen.dart';

/// Test seams. Replaceable in tests.
Future<AdsDashboard> Function({int days}) adsDashboardLoader = fetchAdsDashboard;
Future<AdsCampaigns> Function() adsDashboardCampaignsLoader = fetchAdsCampaigns;

/// One answer from the dashboard plus the campaign list, read together.
class _Overview {
  final AdsDashboard dashboard;
  final AdsCampaigns campaigns;
  const _Overview(this.dashboard, this.campaigns);
}

/// The whole account at a glance: what it spent, what it reached, and what needs a person today.
///
/// The figures are the site's own (`today`, `yesterday`, `best`, `worst`, `series[].pct`). The
/// list of campaigns comes from `ads/campaigns` rather than the dashboard's own rows, because only
/// that answer carries the five states: the dashboard rows say active / approved / declined and
/// nothing about a campaign waiting for review.
class AdsDashboardScreen extends StatefulWidget {
  const AdsDashboardScreen({super.key});

  @override
  State<AdsDashboardScreen> createState() => _AdsDashboardScreenState();
}

class _AdsDashboardScreenState extends State<AdsDashboardScreen> {
  late Future<_Overview> _future;
  int _days = 14;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<_Overview> _load() async {
    final results = await Future.wait<dynamic>([
      adsDashboardLoader(days: _days),
      adsDashboardCampaignsLoader(),
    ]);
    return _Overview(results[0] as AdsDashboard, results[1] as AdsCampaigns);
  }

  void _reload() => setState(() => _future = _load());

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        /* the title, the day picker and the refresh button share one 360dp row: at the theme's
           24px the Arabic title ran out of room and the app bar cut it with an ellipsis. It
           scales down to fit instead, and never truncates. */
        title: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerStart,
          child: Text(tr('Ad overview'), maxLines: 1, softWrap: false),
        ),
        actions: [
          DropdownButton<int>(
            key: const ValueKey('ads-dashboard-days'),
            value: _days,
            underline: const SizedBox.shrink(),
            items: const [7, 14, 30, 90].map((d) => DropdownMenuItem(value: d, child: Text('$d'))).toList(),
            onChanged: (v) {
              if (v == null) return;
              setState(() {
                _days = v;
                _future = _load();
              });
            },
          ),
          IconButton(key: const ValueKey('ads-dashboard-refresh'), onPressed: _reload, icon: const Icon(Icons.refresh)),
        ],
      ),
      body: FutureBuilder<_Overview>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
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
          final o = snap.data!;
          final d = o.dashboard;
          final symbol = o.campaigns.pricing.symbol;
          final attention = _needsAttention(o.campaigns.campaigns);
          return RefreshIndicator(
            onRefresh: () async => _reload(),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              children: [
                Row(children: [
                  Expanded(child: _tile(context, tr('Today'), d.todaySpendWith(symbol), scheme.primary,
                      sub: '${d.todayImpressions} ${tr('views')} · ${d.todayClicks} ${tr('clicks')}')),
                  const SizedBox(width: 10),
                  Expanded(child: _tile(context, tr('Yesterday'), d.yesterdaySpendWith(symbol), scheme.secondary)),
                ]),
                const SizedBox(height: 10),
                _bestTile(context, d, symbol),
                const SizedBox(height: 16),
                Row(children: [
                  Text(tr('Daily spend'), style: const TextStyle(fontWeight: FontWeight.w700)),
                  const Spacer(),
                  Text('${d.dataDays} / ${d.windowDays} ${tr('days with figures')}', style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                ]),
                const SizedBox(height: 8),
                if (d.series.isEmpty)
                  Padding(padding: const EdgeInsets.symmetric(vertical: 16), child: Text(tr('No figures for this period yet')))
                else
                  _Series(days: d.series, symbol: symbol),
                const SizedBox(height: 20),
                Text('${tr('Needs attention')} (${attention.length})', style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                if (attention.isEmpty)
                  Text(tr('Nothing needs a decision right now.'), style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant))
                else
                  for (final entry in attention.entries) _AttentionRow(campaign: entry.key, why: entry.value, onTap: () => _open(entry.key)),
                const SizedBox(height: 20),
                Text('${tr('All campaigns')} (${o.campaigns.campaigns.length})', style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                for (final c in o.campaigns.campaigns) _CampaignRow(campaign: c, onTap: () => _open(c)),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _bestTile(BuildContext context, AdsDashboard d, String symbol) {
    final scheme = Theme.of(context).colorScheme;
    final title = d.bestTitle;
    final units = d.bestUnits;
    final spend = d.bestSpend;
    return Container(
      key: const ValueKey('ads-best-tile'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: scheme.tertiary.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(16)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(tr('Best campaign'), style: TextStyle(fontSize: 12, color: scheme.tertiary)),
        const SizedBox(height: 4),
        Text(title.isEmpty ? '-' : title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        if (units.isNotEmpty)
          Text('$units ${tr('clicks')} · ${spend.isEmpty ? '-' : spend}', style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
      ]),
    );
  }

  Future<void> _open(Map<String, dynamic> c) async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => AdsCampaignScreen(campaignId: '${c['campaign_id'] ?? ''}', initial: c)),
    );
    if (mounted) _reload();
  }

  /// The campaigns the site's own state says need a person, with the site's own reason.
  Map<Map<String, dynamic>, String> _needsAttention(List<Map<String, dynamic>> campaigns) {
    final out = <Map<String, dynamic>, String>{};
    for (final c in campaigns) {
      final status = adsStatusOf(c);
      final reason = '${c['decline_reason'] ?? ''}'.trim();
      if (status == 'declined') {
        out[c] = reason.isEmpty ? tr('Declined by the site') : '${tr('Declined')}: $reason';
      } else if (status == 'pending') {
        out[c] = tr('Waiting for the site\'s review');
      } else if (status == 'active' && !adsBool(c, 'can_serve_today')) {
        out[c] = tr('It cannot serve today: its daily limit is used up or its budget is spent');
      }
    }
    return out;
  }

  Widget _tile(BuildContext context, String label, String value, Color color, {String? sub}) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(16)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: TextStyle(fontSize: 12, color: color)),
          const SizedBox(height: 4),
          Text(value.isEmpty ? '-' : value, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          if (sub != null && sub.isNotEmpty)
            Text(sub, style: TextStyle(fontSize: 11, color: Theme.of(context).colorScheme.onSurfaceVariant)),
        ]),
      );
}

class _Series extends StatelessWidget {
  final List<AdsDay> days;
  final String symbol;
  const _Series({required this.days, required this.symbol});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final shown = days.length > 30 ? days.sublist(days.length - 30) : days;
    return SizedBox(
      key: const ValueKey('ads-dashboard-series'),
      height: 100,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final d in shown)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 1),
                child: Tooltip(
                  message: '${d.label} — ${d.spendWith(symbol)}',
                  child: Container(
                    height: 4 + (96 * (d.pct.clamp(0, 100)) / 100),
                    decoration: BoxDecoration(color: scheme.primary.withValues(alpha: 0.75), borderRadius: BorderRadius.circular(3)),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _AttentionRow extends StatelessWidget {
  final Map<String, dynamic> campaign;
  final String why;
  final VoidCallback onTap;
  const _AttentionRow({required this.campaign, required this.why, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      key: ValueKey('ads-attention-${campaign['campaign_id']}'),
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: scheme.errorContainer.withValues(alpha: 0.35), borderRadius: BorderRadius.circular(14)),
        child: Row(children: [
          Icon(Icons.error_outline, size: 18, color: scheme.error),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(cleanServerText(campaign['title']), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
              Text(why, style: TextStyle(fontSize: 12, color: scheme.error)),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _CampaignRow extends StatelessWidget {
  final Map<String, dynamic> campaign;
  final VoidCallback onTap;
  const _CampaignRow({required this.campaign, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final status = adsStatusOf(campaign);
    return InkWell(
      key: ValueKey('ads-dashboard-campaign-${campaign['campaign_id']}'),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(cleanServerText(campaign['title']), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
              Text('${tr('Spent')}: ${adsValue(campaign, 'spend')} · ${tr('Available to spend')}: ${adsAvailable(campaign)}',
                  style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
            ]),
          ),
          Text(adsStatusLabel(status), style: TextStyle(fontSize: 12, color: adsStatusColor(context, status))),
        ]),
      ),
    );
  }
}
