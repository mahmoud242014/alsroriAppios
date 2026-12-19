import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../utilities/functions.dart';
import '../../utilities/money_text.dart';
import 'profile_screen.dart';

/// One page of GET feed/affiliates (offset is a page index, as on the site). Replaceable in tests.
Future<Map<String, dynamic>> Function(int offset) affiliatesFetcher = (offset) => sendAPIRequest('feed/affiliates', queryParameters: {'offset': '$offset'});

String _s(dynamic v) => v == null ? '' : v.toString();
/// The site's order - amount, one non-breaking space, then the symbol - with each side
/// LRM-guarded so it reads the same in Arabic and English.
String sepMoney(String formatted) {
  final m = RegExp(r'[0-9][0-9.,]*').firstMatch(formatted);
  if (m == null) return formatted;
  final sym = MoneyFormat.learn(formatted);
  /* printed as it arrives, in the site's order: right-to-left puts the symbol on the left */
  return '${m.group(0)}\u00A0$sym';
}


/// The site's Settings > Affiliates page: the viewer's link, balance, payout rules and referred people.
/// Read only: the app does not withdraw or transfer this balance.
class AffiliatesScreen extends StatefulWidget {
  const AffiliatesScreen({super.key});

  @override
  State<AffiliatesScreen> createState() => _AffiliatesScreenState();
}

class _AffiliatesScreenState extends State<AffiliatesScreen> {
  Map<String, dynamic>? _data;
  final List<Map> _people = [];
  bool _loading = true, _more = false, _hasMore = false, _failed = false, _moreFailed = false;
  int _page = 0;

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
      final r = await affiliatesFetcher(0);
      if (r['statusCode'] == 200 && r['body']['data'] is Map) {
        final d = Map<String, dynamic>.from(r['body']['data'] as Map);
        _data = d;
        _people
          ..clear()
          ..addAll([for (final e in (d['affiliates'] is List ? d['affiliates'] as List : const [])) if (e is Map) e]);
        _page = 0;
        _hasMore = r['body']['has_more'] == true;
      } else {
        _failed = true;
      }
    } catch (_) {
      _failed = true;
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _loadMore() async {
    setState(() {
      _more = true;
      _moreFailed = false;
    });
    try {
      final r = await affiliatesFetcher(_page + 1);
      if (r['statusCode'] == 200 && r['body']['data'] is Map) {
        final got = [for (final e in ((r['body']['data'] as Map)['affiliates'] is List ? (r['body']['data'] as Map)['affiliates'] as List : const [])) if (e is Map) e];
        final seen = _people.map((e) => _s(e['user_id'])).toSet();
        _people.addAll(got.where((e) => seen.add(_s(e['user_id']))));
        _page += 1;
        _hasMore = r['body']['has_more'] == true && got.isNotEmpty;
      } else {
        _moreFailed = true;
      }
    } catch (_) {
      _moreFailed = true;
    }
    if (mounted) setState(() => _more = false);
  }

  String _rulesText(Map d) {
    final levels = d['levels'] is List ? d['levels'] as List : const [];
    final pct = _s(d['payment_type']) != 'fixed' && _s(d['type']) != 'registration';
    final parts = [
      for (final l in levels)
        if (l is Map) '${pct ? '${_s(l['percentage'])}%' : sepMoney(_s(l['per_user_formatted']))} (${tr('Level')} ${_s(l['level'])})'
    ];
    final head = '${tr('Earn up to')} ${parts.join(', ')} ${tr(pct ? 'From the package or monetized content price of your refered user' : 'For each user you will refer')}.';
    final when = _s(d['type']) == 'registration' ? tr('new user registered') : tr('new user registered & bought a package or monetized content');
    return '$head\n${tr('You will be paid when')} $when';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('Affiliates'))),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : (_failed || _data == null)
              ? Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text(tr('Could not load. Try again later.'), key: const Key('aff_error')),
                    TextButton(key: const Key('aff_retry'), onPressed: _load, child: Text(tr('Retry'))),
                  ]),
                )
              : _content(_data!),
    );
  }

  Widget _content(Map d) {
    final link = _s(d['link']);
    return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 96), children: [
      Card(
        child: Padding(padding: const EdgeInsets.all(14), child: Text(_rulesText(d), key: const Key('aff_rules'))),
      ),
      const SizedBox(height: 12),
      Text(tr('Your affiliate link is'), style: Theme.of(context).textTheme.titleSmall),
      const SizedBox(height: 6),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(border: Border.all(color: Theme.of(context).dividerColor), borderRadius: BorderRadius.circular(10)),
        child: Row(children: [
          Expanded(child: Text(link, key: const Key('aff_link'), textDirection: ui.TextDirection.ltr, maxLines: 2, overflow: TextOverflow.ellipsis)),
          IconButton(
            key: const Key('aff_copy'),
            tooltip: tr('Copy'),
            icon: const Icon(Icons.copy),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: link));
              if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Copied'))));
            },
          ),
          IconButton(key: const Key('aff_share'), tooltip: tr('Share'), icon: const Icon(Icons.share_outlined), onPressed: () => SharePlus.instance.share(ShareParams(text: link))),
        ]),
      ),
      const SizedBox(height: 14),
      Card(
        color: Theme.of(context).colorScheme.primaryContainer,
        child: ListTile(
          leading: const Icon(Icons.volunteer_activism_outlined),
          title: Text(tr('Affiliates Money Balance')),
          trailing: Text(sepMoney(_s(d['balance_formatted'])), key: const Key('aff_balance'), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
        ),
      ),
      const SizedBox(height: 8),
      if (_people.isEmpty)
        Padding(padding: const EdgeInsets.all(24), child: Center(child: Text(tr('No affiliates'), key: const Key('aff_empty'))))
      else ...[
        for (final u in _people)
          ListTile(
            key: Key('aff_${_s(u['user_id'])}'),
            contentPadding: EdgeInsets.zero,
            leading: CircleAvatar(backgroundImage: _s(u['user_picture']).isEmpty ? null : CachedNetworkImageProvider(_s(u['user_picture']), maxWidth: 192)),
            title: Text('${_s(u['user_firstname'])} ${_s(u['user_lastname'])}'.trim()),
            subtitle: Align(alignment: AlignmentDirectional.centerStart, child: Text('@${_s(u['user_name'])}', textDirection: ui.TextDirection.ltr)),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ProfileScreen(username: _s(u['user_name'])))),
          ),
        if (_hasMore)
          Center(
            child: TextButton(key: const Key('aff_more'), onPressed: _more ? null : _loadMore, child: Text(_moreFailed ? tr('Retry') : tr('See More'))),
          ),
      ],
    ]);
  }
}
