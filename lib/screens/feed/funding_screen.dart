import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../utilities/functions.dart';
import '../../utilities/module_flags.dart' show ModuleFlags, moduleFlagsReader;
import 'funding_write_screen.dart' show FundingWriteScreen;

/// The site's own funding page, from its own route `funding/list?country=&page=`.
///
/// It is one list, newest first. The site has no tabs, no categories and no sorts here, so neither
/// does this screen; the country filter appears only when the site's own location filter is on, and
/// the pager is its own «المزيد من التمويل». `feed/posts?filter=funding` is deliberately not used: it
/// answers 200 with the generic post list, which is why that route looked empty.
///
/// Test seam: replaces the listing call.
Future<Map<String, dynamic>> Function(Map<String, String> query) fundingRequest =
    (query) async => Map<String, dynamic>.from(
        await sendAPIRequest('funding/list', queryParameters: query));

String _s(dynamic v) => v == null ? '' : decodeHtmlEntities(v.toString());

class FundingRow {
  final String id;
  final String title;
  final String cover;
  final num amount;
  final num raised;
  final int donations;
  final String author;
  final String time;

  /// The site says this viewer may edit and delete this campaign (`manage_post`).
  final bool manage;

  /// The row as the site sent it: the edit form prefills from it, so nothing is fetched again.
  final Map detail;

  const FundingRow({
    required this.id,
    this.title = '',
    this.cover = '',
    this.amount = 0,
    this.raised = 0,
    this.donations = 0,
    this.author = '',
    this.time = '',
    this.manage = false,
    this.detail = const {},
  });

  static FundingRow? from(dynamic row) {
    if (row is! Map) return null;
    final id = _s(row['post_id']).trim();
    if (id.isEmpty) return null;
    num n(dynamic v) => v is num ? v : num.tryParse(_s(v)) ?? 0;
    return FundingRow(
      id: id,
      title: _s(row['title']).trim(),
      cover: _s(row['cover']).trim(),
      amount: n(row['amount']),
      raised: n(row['raised_amount']),
      donations: n(row['total_donations']).toInt(),
      author: _s(row['author_name']).trim(),
      time: _s(row['time']).trim(),
      manage: isTrue(row['manage_post']),
      detail: Map<String, dynamic>.from(row),
    );
  }
}

class FundingScreen extends StatefulWidget {
  const FundingScreen({super.key, this.openCampaign, this.imageBuilder});

  final void Function(BuildContext, FundingRow)? openCampaign;
  final Widget Function(String url)? imageBuilder;

  @override
  State<FundingScreen> createState() => _FundingScreenState();
}

class _FundingScreenState extends State<FundingScreen> {
  List<FundingRow> _items = const [];
  Map _words = const {};
  List<(String, String)> _countries = const [];
  String _country = '';
  bool _loading = true;
  bool _error = false;
  bool _hasMore = false;
  int _page = 1;
  ModuleFlags? _flags;

  @override
  void initState() {
    super.initState();
    _load();
    _loadFlags();
  }

  /// The site's own switches decide whether starting a campaign is offered here at all.
  Future<void> _loadFlags() async {
    final f = await moduleFlagsReader();
    if (f != null && mounted) setState(() => _flags = f);
  }

  Future<void> _load({bool append = false}) async {
    setState(() {
      if (!append) {
        _loading = true;
        _error = false;
        _page = 1;
      }
    });
    try {
      final r = await fundingRequest({
        if (_country.isNotEmpty) 'country': _country,
        'page': append ? '${_page + 1}' : '1',
      });
      final body = r['body'] is Map ? r['body'] as Map : const {};
      final d = body['data'] is Map ? body['data'] as Map : const {};
      /* the site's own key is `requests`, not `funding`: the answer is
         {country, requests: [...], paging, words} */
      final rows = (d['requests'] as List?) ?? const [];
      final parsed = [for (final row in rows) FundingRow.from(row)].whereType<FundingRow>().toList();
      final paging = d['paging'] is Map ? d['paging'] as Map : const {};
      final words = d['words'] is Map ? d['words'] as Map : const {};
      final countries = <(String, String)>[];
      final cl = d['countries'] ?? d['filters'];
      if (cl is List) {
        for (final c in cl) {
          if (c is Map) {
            final id = _s(c['country_id'] ?? c['id'] ?? c['key']).trim();
            final n = _s(c['name'] ?? c['label']).trim();
            if (id.isNotEmpty && n.isNotEmpty) countries.add((id, n));
          }
        }
      }
      if (!mounted) return;
      setState(() {
        _items = append ? [..._items, ...parsed] : parsed;
        _words = words;
        if (countries.isNotEmpty) _countries = countries;
        _hasMore = paging['has_more'] == true;
        if (_words['title'] != null) {}
        if (append) _page = _page + 1;
        _loading = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = true;
        });
      }
    }
  }

  String _w(String key, String fallback) {
    final v = _s(_words[key]).trim();
    return v.isEmpty ? fallback : v;
  }

  String _money(num v) => v.toStringAsFixed(2);

  /// The site's own form, opened on this campaign's values, through feed/funding/edit.
  Future<void> _editCampaign(FundingRow f) async {
    final saved = await Navigator.of(context).push<bool>(
        MaterialPageRoute(builder: (_) => FundingWriteScreen(existing: f.detail, postId: f.id)));
    if (saved == true && mounted) await _load();
  }

  /// feed/funding/delete takes the id and answers with the campaign it removed.
  Future<void> _deleteCampaign(FundingRow f) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: ValueKey('funding_delete_confirm_${f.id}'),
        title: Text(tr('Delete campaign')),
        content: Text(tr('Delete this campaign? This cannot be undone.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Cancel'))),
          FilledButton(
              key: ValueKey('funding_delete_yes_${f.id}'),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(tr('Delete'))),
        ],
      ),
    );
    if (yes != true) return;
    String? error;
    try {
      final r = await sendAPIRequest('feed/funding/delete', method: 'POST', body: {'id': f.id});
      if (r['statusCode'] == 200) {
        if (mounted) setState(() => _items = _items.where((e) => e.id != f.id).toList());
        return;
      }
      final b = r['body'];
      error = (b is Map ? (b['message'] ?? b['error']) : null)?.toString() ?? tr('Could not delete');
    } catch (_) {
      error = tr('Could not delete');
    }
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error)));
  }

  void _open(FundingRow f) {
    final opener = widget.openCampaign;
    if (opener != null) return opener(context, f);
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => FundingScreen(openCampaign: null)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_w('title', tr('Funding')))),
      floatingActionButton: _flags?.mayStartCampaign == true
          ? FloatingActionButton.extended(
        key: const ValueKey('funding_create'),
        heroTag: 'funding_create',
        icon: const Icon(Icons.volunteer_activism_outlined),
        label: Text(tr('Start a campaign')),
        onPressed: () async {
          final ok = await Navigator.of(context)
              .push<bool>(MaterialPageRoute(builder: (_) => const FundingWriteScreen()));
          if (ok == true && mounted) await _load();
        },
      )
          : null,
      body: Column(children: [
        if (_s(_words['description']).isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 2),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(_s(_words['description']),
                  key: const Key('funding_subtitle'),
                  style: TextStyle(fontSize: 13, color: Theme.of(context).colorScheme.onSurfaceVariant)),
            ),
          ),
        if (_countries.isNotEmpty)
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              children: [
                for (final c in [('', tr('All')), ..._countries])
                  Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: ChoiceChip(
                      key: Key('funding_country_${c.$1.isEmpty ? 'all' : c.$1}'),
                      label: Text(c.$2),
                      selected: _country == c.$1,
                      onSelected: (_) {
                        setState(() => _country = c.$1);
                        _load();
                      },
                    ),
                  ),
              ],
            ),
          ),
        Expanded(child: _body()),
      ]),
    );
  }

  Widget _body() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error) {
      return Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(tr('Could not load. Try again later.'), key: const Key('funding_error')),
        const SizedBox(height: 8),
        OutlinedButton(key: const Key('funding_retry'), onPressed: () => _load(), child: Text(tr('Retry'))),
      ]));
    }
    if (_items.isEmpty) {
      return Center(
          child: Text(_w('no_data', tr('There is nothing to show')), key: const Key('funding_empty')));
    }
    return ListView.builder(
      key: const Key('funding_list'),
      padding: const EdgeInsets.all(10),
      itemCount: _items.length + (_hasMore ? 1 : 0),
      itemBuilder: (context, i) {
        if (i == _items.length) {
          return Center(
              child: TextButton(
                  key: const Key('funding_more'),
                  onPressed: () => _load(append: true),
                  child: Text(_w('see_more', _w('more', 'المزيد من التمويل')))));
        }
        final f = _items[i];
        final progress = f.amount > 0 ? (f.raised / f.amount).clamp(0.0, 1.0).toDouble() : 0.0;
        return Card(
          key: Key('funding_${f.id}'),
          clipBehavior: Clip.antiAlias,
          margin: const EdgeInsets.only(bottom: 12),
          child: InkWell(
            onTap: () => _open(f),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (f.cover.isNotEmpty)
                AspectRatio(
                  aspectRatio: 16 / 9,
                  child: widget.imageBuilder?.call(f.cover) ??
                      Image.network(f.cover, fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => const SizedBox()),
                ),
              Padding(
                padding: const EdgeInsets.all(12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(
                        child: Text(f.title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700))),
                    if (f.manage)
                      PopupMenuButton<String>(
                        key: Key('funding_menu_${f.id}'),
                        icon: const Icon(Icons.more_horiz, size: 20),
                        onSelected: (v) => v == 'edit' ? _editCampaign(f) : _deleteCampaign(f),
                        itemBuilder: (_) => [
                          PopupMenuItem(
                              value: 'edit', key: Key('funding_edit_${f.id}'), child: Text(tr('Edit campaign'))),
                          PopupMenuItem(
                              value: 'delete', key: Key('funding_delete_${f.id}'), child: Text(tr('Delete campaign'))),
                        ],
                      ),
                  ]),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(value: progress, minHeight: 6),
                  ),
                  const SizedBox(height: 6),
                  /* «جارٍ من الهدف» reads right to left in the order the site's own card uses; a
                     slash pair reverses on screen and shows the target before the amount raised */
                  Text('${_money(f.raised)} ${_w('raised_of', tr('of'))} ${_money(f.amount)}',
                      key: Key('funding_amount_${f.id}'),
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                  Text('${f.donations} ${_w('donations', 'Donations')}',
                      style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
                  const SizedBox(height: 4),
                  Text('${f.author} · ${f.time}',
                      style: TextStyle(fontSize: 11, color: Theme.of(context).colorScheme.onSurfaceVariant)),
                ]),
              ),
            ]),
          ),
        );
      },
    );
  }
}
