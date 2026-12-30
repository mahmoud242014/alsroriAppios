import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../utilities/ads_api.dart';
import '../../utilities/functions.dart';
import '../../utilities/money_text.dart';
import 'ads_create_screen.dart';

/// Test seams. Replaceable in tests.
Future<AdsCampaignDetail> Function(String id, {int days}) adsCampaignLoader = fetchAdsCampaign;
Future<AdsWriteResult> Function(String id, bool active) adsSetActive = setAdsCampaignActive;
Future<AdsWriteResult> Function(String id) adsDelete = deleteAdsCampaign;

/// One campaign: the site's numbers for it, its daily rows, and the two actions the app may take.
///
/// Stopping and deleting are the site's own routes (ads/status, ads/delete) and its own refund
/// figures; the app shows what came back and never works out a refund itself.
class AdsCampaignScreen extends StatefulWidget {
  final String campaignId;
  final Map<String, dynamic>? initial;
  const AdsCampaignScreen({super.key, required this.campaignId, this.initial});

  @override
  State<AdsCampaignScreen> createState() => _AdsCampaignScreenState();
}

class _AdsCampaignScreenState extends State<AdsCampaignScreen> {
  late Future<AdsCampaignDetail> _future;
  int _days = 14;
  bool _busy = false;
  bool _changed = false;

  @override
  void initState() {
    super.initState();
    _future = adsCampaignLoader(widget.campaignId, days: _days);
  }

  void _reload() => setState(() => _future = adsCampaignLoader(widget.campaignId, days: _days));

  Future<void> _setActive(bool active) async {
    setState(() => _busy = true);
    try {
      final r = await adsSetActive(widget.campaignId, active);
      if (!mounted) return;
      _changed = true;
      final refunded = adsRefunded(r.pricing.raw);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(active ? tr('The campaign is running again') : tr('The campaign is paused'))));
      if (!active && refunded.isNotEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${tr('Returned to your balance')}: $refunded')));
      }
      _reload();
    } on AdsException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr('Delete this campaign?')),
        content: Text(tr('It stops now and the rest of its budget goes back to your balance. This cannot be undone.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('Cancel'))),
          FilledButton(
            key: const ValueKey('ads-delete-confirm'),
            onPressed: () => Navigator.pop(c, true),
            child: Text(tr('Delete')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      final r = await adsDelete(widget.campaignId);
      if (!mounted) return;
      final refunded = adsRefunded(r.pricing.raw);
      Navigator.pop(context, true);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(refunded.isEmpty ? tr('The campaign was deleted') : '${tr('Deleted. Returned to your balance')}: $refunded')));
    } on AdsException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: true,
      onPopInvokedWithResult: (didPop, _) {},
      child: Scaffold(
        appBar: AppBar(
          title: Text(tr('Campaign')),
          leading: BackButton(onPressed: () => Navigator.pop(context, _changed)),
          actions: [
            IconButton(
              key: const ValueKey('ads-refresh'),
              onPressed: _busy ? null : _reload,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: FutureBuilder<AdsCampaignDetail>(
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
                    Text('${ads?.message ?? e}', textAlign: TextAlign.center, key: const ValueKey('ads-detail-error')),
                    const SizedBox(height: 12),
                    if (ads == null || ads.canRetry) FilledButton(onPressed: _reload, child: Text(tr('Try again'))),
                  ]),
                ),
              );
            }
            final detail = snap.data!;
            final c = detail.campaign;
            final status = adsStatusOf(c);
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              children: [
                Row(children: [
                  Expanded(
                    child: Text(decodeHtmlEntities('${c['title'] ?? ''}'),
                        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                        color: adsStatusColor(context, status).withValues(alpha: 0.15), borderRadius: BorderRadius.circular(20)),
                    child: Text(adsStatusLabel(status),
                        key: const ValueKey('ads-detail-status'),
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: adsStatusColor(context, status))),
                  ),
                ]),
                if (status == 'declined' && '${c['decline_reason'] ?? ''}'.trim().isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text('${tr('Reason')}: ${cleanServerText(c['decline_reason'])}',
                        style: TextStyle(color: Theme.of(context).colorScheme.error)),
                  ),
                const SizedBox(height: 12),
                _Figures(campaign: c),
                const SizedBox(height: 16),
                Row(children: [
                  Text(tr('Daily figures'), style: const TextStyle(fontWeight: FontWeight.w700)),
                  const Spacer(),
                  DropdownButton<int>(
                    key: const ValueKey('ads-days'),
                    value: _days,
                    items: const [7, 14, 30, 90].map((d) => DropdownMenuItem(value: d, child: Text('$d'))).toList(),
                    onChanged: (v) {
                      if (v == null) return;
                      setState(() {
                        _days = v;
                        _future = adsCampaignLoader(widget.campaignId, days: _days);
                      });
                    },
                  ),
                ]),
                if (detail.days.isEmpty)
                  Padding(padding: const EdgeInsets.symmetric(vertical: 16), child: Text(tr('No figures for this period yet')))
                else ...[
                  const SizedBox(height: 8),
                  _SpendBars(days: detail.days),
                  const SizedBox(height: 12),
                  _DaysTable(days: detail.days),
                ],
                const SizedBox(height: 20),
                if (status == 'active')
                  OutlinedButton.icon(
                    key: const ValueKey('ads-pause'),
                    onPressed: _busy ? null : () => _setActive(false),
                    icon: const Icon(Icons.pause),
                    label: Text(tr('Pause the campaign')),
                  ),
                if (status == 'paused')
                  FilledButton.icon(
                    key: const ValueKey('ads-resume'),
                    onPressed: _busy ? null : () => _setActive(true),
                    icon: const Icon(Icons.play_arrow),
                    label: Text(tr('Run it again')),
                  ),
                if (status == 'pending')
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(tr('Waiting for the site\'s review. Nothing is charged until it runs.')),
                  ),
                const SizedBox(height: 8),
                if (status != 'ended')
                  TextButton.icon(
                    key: const ValueKey('ads-delete'),
                    onPressed: _busy ? null : _delete,
                    icon: const Icon(Icons.delete_outline),
                    label: Text(tr('Delete the campaign')),
                    style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
                  ),
                if ('${c['objective'] ?? ''}'.isNotEmpty || '${c['ads_type'] ?? ''}'.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: TextButton.icon(
                      key: const ValueKey('ads-edit'),
                      onPressed: _busy
                          ? null
                          : () async {
                              final changed = await Navigator.of(context).push<bool>(
                                  MaterialPageRoute(builder: (_) => AdsCreateScreen(campaign: c)));
                              if (changed == true) {
                                _changed = true;
                                _reload();
                              }
                            },
                      icon: const Icon(Icons.edit_outlined),
                      label: Text(tr('Edit')),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Figures extends StatelessWidget {
  final Map<String, dynamic> campaign;
  const _Figures({required this.campaign});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final pairs = <List<String>>[
      [tr('Budget'), adsValue(campaign, 'budget')],
      [tr('Spent'), adsValue(campaign, 'spend')],
      [tr('Available to spend'), adsAvailable(campaign)],
      [tr('Today'), adsValue(campaign, 'today_spend')],
      [tr('Daily limit'), adsValue(campaign, 'daily_limit')],
      [tr('Views'), '${campaign['views'] ?? 0}'],
      [tr('Clicks'), '${campaign['clicks'] ?? 0}'],
      [tr('CTR'), '${campaign['ctr'] ?? 0}'],
      [tr('Reach'), '${campaign['potential_reach'] ?? 0}'],
      [tr('Starts'), adsDateOnly('${campaign['start_date'] ?? ''}')],
      [tr('Ends'), adsDateOnly('${campaign['end_date'] ?? ''}')],
    ];
    return Container(
      key: const ValueKey('ads-detail-figures'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: scheme.surfaceContainerLow, borderRadius: BorderRadius.circular(16)),
      child: Wrap(
        runSpacing: 10,
        spacing: 8,
        children: [
          for (final p in pairs)
            SizedBox(
              width: (MediaQuery.of(context).size.width - 32 - 28 - 8) / 2,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(p[0], style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                Text(p[1].isEmpty ? '-' : p[1], style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
              ]),
            ),
        ],
      ),
    );
  }
}

/// Bars whose heights are the site's own `pct`, not a share this screen worked out.
class _SpendBars extends StatelessWidget {
  final List<AdsDay> days;
  const _SpendBars({required this.days});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    /* ads/campaign answers its days newest first; a bar chart reads left to right in time */
    final ordered = days.reversed.toList();
    final shown = ordered.length > 30 ? ordered.sublist(ordered.length - 30) : ordered;
    return SizedBox(
      key: const ValueKey('ads-spend-bars'),
      height: 96,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final d in shown)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 1),
                child: Tooltip(
                  message: '${d.label} — ${d.spendWith(MoneyFormat.symbol)}',
                  child: Container(
                    height: 4 + (92 * (d.pct.clamp(0, 100)) / 100),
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

class _DaysTable extends StatelessWidget {
  final List<AdsDay> days;
  const _DaysTable({required this.days});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    /* the site sends the newest day first, which is the order a table wants */
    final rows = days;
    return Container(
      key: const ValueKey('ads-days-table'),
      decoration: BoxDecoration(color: scheme.surfaceContainerLow, borderRadius: BorderRadius.circular(16)),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Column(children: [
        Row(children: [
          Expanded(flex: 3, child: Text(tr('Day'), style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant))),
          Expanded(flex: 2, child: Text(tr('Views'), textAlign: TextAlign.end, style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant))),
          Expanded(flex: 2, child: Text(tr('Clicks'), textAlign: TextAlign.end, style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant))),
          Expanded(flex: 3, child: Text(tr('Spent'), textAlign: TextAlign.end, style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant))),
        ]),
        for (final d in rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(children: [
              Expanded(flex: 3, child: Text(d.label, style: const TextStyle(fontSize: 13))),
              Expanded(flex: 2, child: Text(d.impressions, textAlign: TextAlign.end, style: const TextStyle(fontSize: 13))),
              Expanded(flex: 2, child: Text(d.clicks, textAlign: TextAlign.end, style: const TextStyle(fontSize: 13))),
              Expanded(flex: 3, child: Text(d.spendWith(MoneyFormat.symbol), textAlign: TextAlign.end, style: const TextStyle(fontSize: 13))),
            ]),
          ),
      ]),
    );
  }
}
