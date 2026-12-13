import 'package:cached_network_image/cached_network_image.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../utilities/functions.dart' show decodeHtmlEntities;
import 'account_overview_screens.dart' show MapLoader, loadCampaigns;
import 'ad_campaign_screens.dart' show CampaignFormScreen, campaignAction;

/// One ad campaign on its own page, drawn natively.
///
/// The site's own single-campaign page is server rendered, and a notification that points at one
/// campaign used to open it in a viewer. The app already loads every campaign for the list
/// (GET feed/ads/campaigns), so this screen reads the same answer and shows one of them: no new
/// endpoint, and nothing invented. A failed load offers a retry instead of an empty page, so it
/// behaves the same offline and online.
class AdCampaignScreen extends StatefulWidget {
  final String campaignId;

  /// The campaign, when it is already known (opened from the list). Saves the request.
  final Map? campaign;

  /// Replaceable in tests.
  final MapLoader? loader;

  const AdCampaignScreen({super.key, required this.campaignId, this.campaign, this.loader});

  @override
  State<AdCampaignScreen> createState() => _AdCampaignScreenState();
}

class _AdCampaignScreenState extends State<AdCampaignScreen> {
  Map? _campaign;
  Map? _info;
  bool _loading = true;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _campaign = widget.campaign;
    _loading = widget.campaign == null;
    if (widget.campaign == null) _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    Map? data;
    try {
      data = await (widget.loader ?? loadCampaigns)();
    } catch (_) {
      data = null;
    }
    if (!mounted) return;
    final found = _find(data);
    setState(() {
      _info = data;
      _campaign = found;
      _loading = false;
      _failed = data == null;
    });
  }

  Map? _find(Map? data) {
    if (data == null) return null;
    for (final row in (data['campaigns'] as List?) ?? const []) {
      if (row is Map && '${row['campaign_id']}' == widget.campaignId) {
        return Map<String, dynamic>.from(row);
      }
    }
    return null;
  }

  String _title() => decodeHtmlEntities('${_campaign?['campaign_title'] ?? ''}');

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_title().isEmpty ? tr('Campaign') : _title())),
      body: _body(context),
    );
  }

  Widget _body(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_failed) {
      return _Message(
        key: const ValueKey('campaign-retry'),
        icon: Icons.cloud_off,
        text: tr('Could not load this campaign.'),
        action: FilledButton(onPressed: _load, child: Text(tr('Try again'))),
      );
    }
    final c = _campaign;
    if (c == null) {
      return _Message(
        key: const ValueKey('campaign-gone'),
        icon: Icons.search_off,
        text: tr('This campaign is not in your list any more.'),
        action: FilledButton(onPressed: _load, child: Text(tr('Refresh'))),
      );
    }
    return _CampaignBody(
      campaign: c,
      info: _info,
      onChanged: _load,
    );
  }
}

class _Message extends StatelessWidget {
  final IconData icon;
  final String text;
  final Widget action;
  const _Message({super.key, required this.icon, required this.text, required this.action});

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 40, color: Theme.of(context).colorScheme.outline),
            const SizedBox(height: 12),
            Text(text, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            action,
          ]),
        ),
      );
}

class _CampaignBody extends StatelessWidget {
  final Map campaign;
  final Map? info;
  final VoidCallback onChanged;
  const _CampaignBody({required this.campaign, required this.info, required this.onChanged});

  static String _statusWord(Map c) {
    switch ('${c['status']}') {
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
        return '${c['status'] ?? ''}';
    }
  }

  static String _kindWord(Map c) {
    switch ('${c['ads_type']}') {
      case 'post':
        return tr('Promoted post');
      case 'url':
        return tr('Link');
      default:
        return '${c['ads_type'] ?? ''}';
    }
  }

  static double? _ratio(Map c) {
    final budget = double.tryParse('${c['campaign_budget'] ?? ''}');
    final spent = double.tryParse('${c['campaign_spend'] ?? ''}');
    if (budget == null || spent == null || budget <= 0) return null;
    final r = spent / budget;
    return r.isFinite ? r.clamp(0.0, 1.0) : null;
  }

  static String _rate(Map c) {
    final views = int.tryParse('${c['campaign_views'] ?? 0}') ?? 0;
    final clicks = int.tryParse('${c['campaign_clicks'] ?? 0}') ?? 0;
    if (views <= 0) return '-';
    return '${(clicks * 100 / views).toStringAsFixed(1)}%';
  }

  Future<void> _act(BuildContext context, String action) async {
    final done = await campaignAction(context, campaign, action);
    if (done) onChanged();
  }

  Future<void> _edit(BuildContext context) async {
    final done = await Navigator.of(context).push<bool>(MaterialPageRoute(
        builder: (_) => CampaignFormScreen(campaign: campaign, info: info)));
    if (done == true) onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ratio = _ratio(campaign);
    final image = '${campaign['ads_image'] ?? ''}';
    final target = '${campaign['ads_url'] ?? campaign['ads_post_url'] ?? ''}';
    final canEdit = campaign['ads_type'] == 'url' || campaign['ads_type'] == 'post';

    return ListView(
      key: const ValueKey('campaign-detail'),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        Row(children: [
          Expanded(
            child: Text(decodeHtmlEntities('${campaign['campaign_title'] ?? ''}'),
                style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration:
                BoxDecoration(color: theme.colorScheme.primaryContainer, borderRadius: BorderRadius.circular(20)),
            child: Text(_statusWord(campaign),
                key: const ValueKey('campaign-status'),
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
          ),
        ]),
        const SizedBox(height: 4),
        Text('${campaign['campaign_start_date'] ?? ''} - ${campaign['campaign_end_date'] ?? ''}',
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.outline)),
        const SizedBox(height: 16),
        Card(
          elevation: 0,
          color: theme.colorScheme.surfaceContainerLow,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(
                  child: _Figure(
                    label: tr('Spent'),
                    value: '${campaign['campaign_spend_formatted'] ?? campaign['campaign_spend'] ?? '-'}',
                    key: const ValueKey('campaign-spent'),
                  ),
                ),
                Expanded(
                  child: _Figure(
                    label: tr('Budget'),
                    value: '${campaign['campaign_budget_formatted'] ?? campaign['campaign_budget'] ?? '-'}',
                    key: const ValueKey('campaign-budget'),
                  ),
                ),
              ]),
              if (ratio != null) ...[
                const SizedBox(height: 12),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(value: ratio, minHeight: 6),
                ),
              ],
            ]),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          elevation: 0,
          color: theme.colorScheme.surfaceContainerLow,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(children: [
              Expanded(child: _Figure(label: tr('Views'), value: '${campaign['campaign_views'] ?? 0}')),
              Expanded(child: _Figure(label: tr('Clicks'), value: '${campaign['campaign_clicks'] ?? 0}')),
              Expanded(
                  child: _Figure(label: tr('Click rate'), value: _rate(campaign), key: const ValueKey('campaign-rate'))),
            ]),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          elevation: 0,
          color: theme.colorScheme.surfaceContainerLow,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(children: [
              _Row(label: tr('Type'), value: _kindWord(campaign)),
              if ('${campaign['campaign_bidding'] ?? ''}'.isNotEmpty)
                _Row(
                    label: tr('Billed per'),
                    value: '${campaign['campaign_bidding']}' == 'view' ? tr('View') : tr('Click')),
              if ('${campaign['ads_placement'] ?? ''}'.isNotEmpty)
                _Row(label: tr('Placement'), value: '${campaign['ads_placement']}'),
              if (target.isNotEmpty) _Row(label: tr('Target'), value: target),
              if ('${campaign['ads_description'] ?? ''}'.isNotEmpty)
                _Row(label: tr('Description'), value: decodeHtmlEntities('${campaign['ads_description']}')),
            ]),
          ),
        ),
        if (image.isNotEmpty) ...[
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: CachedNetworkImage(
              imageUrl: image,
              key: const ValueKey('campaign-image'),
              height: 180,
              width: double.infinity,
              fit: BoxFit.cover,
              errorWidget: (_, __, ___) => const SizedBox.shrink(),
            ),
          ),
        ],
        const SizedBox(height: 16),
        Wrap(spacing: 8, runSpacing: 8, children: [
          if (canEdit)
            FilledButton.tonalIcon(
              key: const ValueKey('campaign-edit'),
              onPressed: () => _edit(context),
              icon: const Icon(Icons.edit_outlined),
              label: Text(tr('Edit')),
            ),
          if (campaign['status'] == 'active')
            OutlinedButton(
              key: const ValueKey('campaign-stop'),
              onPressed: () => _act(context, 'stop'),
              child: Text(tr('Stop')),
            ),
          if (campaign['status'] == 'stopped' || campaign['status'] == 'paused')
            OutlinedButton(
              key: const ValueKey('campaign-resume'),
              onPressed: () => _act(context, 'resume'),
              child: Text(tr('Resume')),
            ),
          TextButton(
            key: const ValueKey('campaign-delete'),
            onPressed: () => _act(context, 'delete'),
            child: Text(tr('Delete'), style: TextStyle(color: theme.colorScheme.error)),
          ),
        ]),
      ],
    );
  }
}

class _Figure extends StatelessWidget {
  final String label;
  final String value;
  const _Figure({super.key, required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(value, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
      const SizedBox(height: 2),
      Text(label, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.outline)),
    ]);
  }
}

class _Row extends StatelessWidget {
  final String label;
  final String value;
  const _Row({required this.label, required this.value});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 110, child: Text(label)),
          const SizedBox(width: 12),
          Expanded(child: Text(value, style: const TextStyle(fontWeight: FontWeight.w600))),
        ]),
      );
}
