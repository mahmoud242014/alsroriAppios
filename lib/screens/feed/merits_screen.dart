import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../utilities/functions.dart';
import 'profile_screen.dart';
import '../../widgets/empty_state.dart';

/// GET feed/merits with the chosen category. Replaceable in tests.
Future<Map<String, dynamic>> Function(Map<String, String> query) meritsFetcher = (q) => sendAPIRequest('feed/merits', queryParameters: q);

String _s(dynamic v) => v == null ? '' : v.toString();

/// The site's Merits page, read only: the viewer's cycle balance, top user of each category and the
/// ranking (filterable by category). Sending a merit is NOT in the app yet.
class MeritsTab extends StatefulWidget {
  const MeritsTab({super.key});

  @override
  State<MeritsTab> createState() => _MeritsTabState();
}

class _MeritsTabState extends State<MeritsTab> {
  Map<String, dynamic>? _d;
  bool _loading = true, _off = false, _failed = false;
  String _cat = 'all';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final r = await meritsFetcher({if (_cat != 'all') 'category': _cat});
      if (r['statusCode'] == 200 && r['body']['data'] is Map) {
        _d = Map<String, dynamic>.from(r['body']['data'] as Map);
        _off = false;
      } else if (r['statusCode'] == 404) {
        _off = true;
      } else {
        _failed = true;
      }
    } catch (_) {
      _failed = true;
    }
    if (mounted) setState(() => _loading = false);
  }

  List<Map> _list(dynamic v) => [for (final e in (v is List ? v : const [])) if (e is Map) e];

  String _name(Map u) => '${_s(u['user_firstname'])} ${_s(u['user_lastname'])}'.trim();

  Widget _person(Map u, {Widget? trailing, Key? key, Widget? lead}) => ListTile(
        key: key,
        contentPadding: EdgeInsets.zero,
        leading: lead ?? CircleAvatar(backgroundImage: _s(u['user_picture']).isEmpty ? null : CachedNetworkImageProvider(_s(u['user_picture']), maxWidth: 192)),
        title: Text(_name(u)),
        subtitle: Align(alignment: AlignmentDirectional.centerStart, child: Text('@${_s(u['user_name'])}', textDirection: ui.TextDirection.ltr)),
        trailing: trailing,
        onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ProfileScreen(username: _s(u['user_name'])))),
      );

  @override
  Widget build(BuildContext context) {
    if (_loading && _d == null) return const Center(child: CircularProgressIndicator());
    if (_off) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(tr('Merits are not available.'), key: const Key('merits_off'))));
    if (_failed && _d == null) {
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(tr('Could not load. Try again later.'), key: const Key('merits_error')),
          TextButton(key: const Key('merits_retry'), onPressed: _load, child: Text(tr('Retry'))),
        ]),
      );
    }
    final d = _d!;
    final bal = d['balance'] is Map ? d['balance'] as Map : const {};
    final cycle = d['cycle'] is Map ? d['cycle'] as Map : const {};
    final cats = _list(d['categories']);
    final top = _list(d['top_users']);
    final ranking = _list(d['ranking']);
    return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 96), children: [
      Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr('Your merits this period'), style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            Text('${tr('Remaining')}: ${_s(bal['remaining'])}', key: const Key('merits_remaining')),
            Text('${tr('Allowed per period')}: ${_s(bal['max'])}', key: const Key('merits_max')),
            Text('${tr('Sent')}: ${_s(bal['sent'])}', key: const Key('merits_sent')),
            Text('${tr('Received')}: ${_s(bal['received'])}', key: const Key('merits_received')),
            const SizedBox(height: 6),
            Text('${_s(cycle['start_date'])} - ${_s(cycle['end_date'])}', textDirection: ui.TextDirection.ltr, style: Theme.of(context).textTheme.bodySmall),
          ]),
        ),
      ),
      if (top.isNotEmpty) ...[
        const SizedBox(height: 12),
        Text(tr('Top of each category'), style: Theme.of(context).textTheme.titleSmall),
        for (final t in top)
          _person(Map.from(t['user'] as Map), key: Key('merits_top_${_s(t['category_id'])}'), trailing: Chip(label: Text(_s(t['category_name'])))),
      ],
      const SizedBox(height: 12),
      Text(tr('Ranking'), style: Theme.of(context).textTheme.titleSmall),
      const SizedBox(height: 6),
      Wrap(spacing: 8, children: [
        ChoiceChip(key: const Key('merits_cat_all'), label: Text(tr('All')), selected: _cat == 'all', onSelected: (_) => _pick('all')),
        for (final c in cats) ChoiceChip(key: Key('merits_cat_${_s(c['category_id'])}'), label: Text(_s(c['category_name'])), selected: _cat == _s(c['category_id']), onSelected: (_) => _pick(_s(c['category_id']))),
      ]),
      if (ranking.isEmpty)
        EmptyState(
            key: const Key('merits_empty'),
            icon: Icons.military_tech_outlined,
            title: tr('No merits yet'))
      else
        for (var i = 0; i < ranking.length; i++)
          _person(ranking[i], key: Key('merits_rank_${_s(ranking[i]['user_id'])}'), lead: CircleAvatar(child: Text('${i + 1}')), trailing: Text(_s(ranking[i]['count']), style: const TextStyle(fontWeight: FontWeight.w700))),
    ]);
  }

  void _pick(String c) {
    if (_cat == c) return;
    _cat = c;
    _load();
  }
}
