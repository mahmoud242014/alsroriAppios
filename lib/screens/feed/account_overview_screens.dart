import 'ad_campaign_detail_screen.dart';
import 'ad_campaign_screens.dart';
import 'explore_screen.dart' show WalletTab;
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../utilities/functions.dart';

typedef MapLoader = Future<Map?> Function();

Future<Map?> _get(String path) async {
  final r = await sendAPIRequest(path);
  // Only an explicit 403 is treated as a refusal. Malformed (400) or missing-route (404) answers are
  // not proof of anything about the account, so they fall through to the generic load error.
  // Wording stays neutral: the exact server exception-to-status mapping is not confirmed.
  if (r['statusCode'] == 403) return {'_unavailable': r['statusCode']};
  if (r['statusCode'] != 200) return null;
  final d = r['body']['data'];
  return d is Map ? d : null;
}

Future<Map?> loadSettings() => _get('feed/settings');

/// Test hook: replaces the campaigns loader with an offline fixture.
Future<Map?> Function()? debugCampaignsLoader;
Future<Map?> loadCampaigns() => debugCampaignsLoader != null ? debugCampaignsLoader!() : _get('feed/ads/campaigns');

Widget _row(String label, String value) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(children: [
        Expanded(child: Text(label)),
        const SizedBox(width: 12),
        Flexible(child: Text(value, textAlign: TextAlign.end, style: const TextStyle(fontWeight: FontWeight.w600))),
      ]),
    );

class _LoadBody extends StatelessWidget {
  final MapLoader loader;
  final Widget Function(Map data) builder;
  const _LoadBody({super.key, required this.loader, required this.builder});
  @override
  Widget build(BuildContext context) => FutureBuilder<Map?>(
        future: loader(),
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
          final d = snap.data;
          if (d != null && d.containsKey('_unavailable')) {
            return Center(
                key: const ValueKey('unavailable'),
                child: Padding(padding: const EdgeInsets.all(32), child: Text(tr('Not available right now'), textAlign: TextAlign.center)));
          }
          if (snap.hasError || d == null) return Center(child: Text(tr('Could not load. Try again later.')));
          return builder(d);
        },
      );
}

/// Read-only view of the account settings the site API exposes
/// (GET feed/settings). No editing: the API has no settings update route.
String _campaignStatus(Map c) {
  switch (c['status']?.toString()) {
    case 'active':
      return tr('Active');
    case 'pending':
      return tr('Pending review');
    case 'declined':
      return tr('Declined');
    case 'ended':
      return tr('Ended');
    case 'stopped':
    case 'paused':
    case 'inactive':
      return tr('Paused');
    default:
      return c['status']?.toString() ?? '';
  }
}

/// The user's own ad campaigns (GET feed/ads/campaigns) with create, edit, stop, resume and
/// delete through the site's campaign rules. Every change asks for confirmation first.
/// Top-ups and payments are not in the app: the wallet is topped up on the website.
class MyCampaignsScreen extends StatefulWidget {
  final MapLoader? loader;
  final AdsPost? post;
  const MyCampaignsScreen({super.key, this.loader, this.post});
  @override
  State<MyCampaignsScreen> createState() => _MyCampaignsScreenState();
}

class _MyCampaignsScreenState extends State<MyCampaignsScreen> {
  int _gen = 0;

  Future<void> _open(Map? campaign, Map info) async {
    final done = await Navigator.of(context).push<bool>(MaterialPageRoute(
        builder: (_) => CampaignFormScreen(campaign: campaign, info: info, post: widget.post)));
    if (done == true && mounted) setState(() => _gen++);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('My ad campaigns'))),
      body: _LoadBody(
        key: ValueKey(_gen),
        loader: widget.loader ?? loadCampaigns,
        builder: (d) {
          final list = (d['campaigns'] as List?) ?? const [];
          return ListView(padding: const EdgeInsets.only(bottom: 16), children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${tr('Wallet balance')}: ${d['wallet_balance_formatted'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                FilledButton.icon(key: const ValueKey('new-campaign'), onPressed: () => _open(null, d), icon: const Icon(Icons.add), label: Text(tr('New campaign'))),
              ]),
            ),
            if (list.isEmpty)
              Padding(padding: const EdgeInsets.all(32), child: Center(child: Text(tr('No campaigns yet')))),
            for (final c in list)
              if (c is Map)
                InkWell(
                  key: ValueKey('campaign-tap-${c['campaign_id']}'),
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => AdCampaignScreen(
                            campaignId: '${c['campaign_id']}',
                            campaign: Map<String, dynamic>.from(c),
                            loader: widget.loader ?? loadCampaigns,
                          ))),
                  child: Container(
                  key: ValueKey('campaign-${c['campaign_id']}'),
                  margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(
                          child: Text(decodeHtmlEntities(c['campaign_title']?.toString() ?? ''),
                              maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16))),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                            color: Theme.of(context).colorScheme.primaryContainer, borderRadius: BorderRadius.circular(20)),
                        child: Text(_campaignStatus(c), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                      ),
                    ]),
                    const SizedBox(height: 8),
                    _row(tr('Period'), '${c['campaign_start_date'] ?? ''} - ${c['campaign_end_date'] ?? ''}'),
                    if (c['campaign_budget_formatted'] != null) _row(tr('Budget'), '${c['campaign_budget_formatted']}'),
                    if (c['campaign_spend_formatted'] != null) _row(tr('Spent'), '${c['campaign_spend_formatted']}'),
                    _row(tr('Views'), '${c['campaign_views'] ?? 0}'),
                    _row(tr('Clicks'), '${c['campaign_clicks'] ?? 0}'),
                    Wrap(spacing: 4, children: [
                      if (c['ads_type'] == 'url' || c['ads_type'] == 'post')
                        TextButton(key: ValueKey('edit-${c['campaign_id']}'), onPressed: () => _open(c, d), child: Text(tr('Edit'))),
                      if (c['status'] == 'active')
                        TextButton(key: ValueKey('stop-${c['campaign_id']}'), onPressed: () async {
                          if (await campaignAction(context, c, 'stop', post: widget.post) && mounted) setState(() => _gen++);
                        }, child: Text(tr('Stop'))),
                      if (c['status'] == 'stopped')
                        TextButton(key: ValueKey('resume-${c['campaign_id']}'), onPressed: () async {
                          if (await campaignAction(context, c, 'resume', post: widget.post) && mounted) setState(() => _gen++);
                        }, child: Text(tr('Resume'))),
                      TextButton(key: ValueKey('delete-${c['campaign_id']}'), onPressed: () async {
                        if (await campaignAction(context, c, 'delete', post: widget.post) && mounted) setState(() => _gen++);
                      }, child: Text(tr('Delete'), style: TextStyle(color: Theme.of(context).colorScheme.error))),
                    ]),
                  ]),
                ),
                ),
          ]);
        },
      ),
    );
  }
}


/// Standalone destination for the wallet balance, points and history.
/// Read-only: top-up, transfer, withdraw and purchases are not in the app.
class WalletScreen extends StatelessWidget {
  const WalletScreen({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tr('Wallet & points'))),
        body: const WalletTab(),
      );
}
