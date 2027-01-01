import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../utilities/functions.dart';
import 'explore_screen.dart' show stripTags;
import 'post_detail_screen.dart';
import 'market_cart_screens.dart' show CartScreen;
import '../../widgets/empty_state.dart';

/// Market browsing with the site's own filters (contract E):
/// GET feed/market?q&location&category_id&sort=latest|price-low|price-high&distance&offset -> data[], has_more.
/// GET feed/market/categories -> data[{category_id, category_name, parent_id, sub_categories[]}].
/// There is no price-range filter on the site, so none is offered.
/// A 404/403 from feed/market means the module is off: the screen says so instead of guessing.
/// A 404/403 from feed/market/categories hides only the category filter.
/// offset is a page index; the first page sends none.

Future<Map<String, dynamic>> Function(Map<String, String> params) marketRequest =
    (params) async => Map<String, dynamic>.from(await sendAPIRequest('feed/market', queryParameters: params));

Future<Map<String, dynamic>> Function() marketCategoriesRequest =
    () async => Map<String, dynamic>.from(await sendAPIRequest('feed/market/categories'));

Duration marketDebounce = const Duration(milliseconds: 400);
Duration marketTimeout = const Duration(seconds: 20);

class MarketBrowseScreen extends StatefulWidget {
  const MarketBrowseScreen({super.key});

  @override
  State<MarketBrowseScreen> createState() => _MarketBrowseScreenState();
}

class _MarketBrowseScreenState extends State<MarketBrowseScreen> {
  final _input = TextEditingController();
  final _location = TextEditingController();
  final _distance = TextEditingController();
  Timer? _debounce;

  bool _off = false; /* feed/market answered 404/403: the site has no market module */
  bool _failed = false;
  bool _loading = false;
  bool _loaded = false;
  bool _hasMore = false;
  int _page = 0;
  int _gen = 0;
  final List<Map> _items = [];

  List<Map<String, dynamic>> _cats = [];
  bool _catsOff = false; /* categories endpoint 404/403: hide only that filter */
  bool _catsFailed = false;
  int? _catParent;
  int? _catSub;
  String _sort = 'latest';
  bool _filtersOpen = false;

  @override
  void initState() {
    super.initState();
    _loadCats();
    _search(reset: true);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _input.dispose();
    _location.dispose();
    _distance.dispose();
    super.dispose();
  }

  Future<void> _loadCats() async {
    try {
      final r = await marketCategoriesRequest().timeout(marketTimeout);
      if (!mounted) return;
      final code = r['statusCode'] is int ? r['statusCode'] as int : int.tryParse('${r['statusCode']}');
      if (code == 404 || code == 403) return setState(() { _catsOff = true; _catsFailed = false; });
      final b = r['body'];
      if (code == 200 && b is Map && b['status'] == 'success' && b['data'] is List) {
        setState(() {
          _cats = [for (final x in (b['data'] as List)) if (x is Map) Map<String, dynamic>.from(x)];
          _catsFailed = false;
        });
      } else {
        setState(() => _catsFailed = true);
      }
    } catch (_) {
      if (mounted) setState(() => _catsFailed = true);
    }
  }

  Map<String, String> _params(int page) {
    final p = <String, String>{};
    final q = _input.text.trim();
    if (q.isNotEmpty) p['q'] = q;
    final loc = _location.text.trim();
    if (loc.isNotEmpty) p['location'] = loc;
    final cat = _catSub ?? _catParent;
    if (cat != null) p['category_id'] = '$cat';
    if (_sort != 'latest') p['sort'] = _sort;
    final dist = _distance.text.trim();
    if (dist.isNotEmpty) p['distance'] = dist;
    if (page > 0) p['offset'] = '$page';
    return p;
  }

  Future<void> _search({bool reset = false}) async {
    if (_loading) return;
    final gen = reset ? ++_gen : _gen;
    final page = reset ? 0 : _page;
    setState(() {
      _loading = true;
      if (reset) {
        _failed = false;
        _off = false;
        _loaded = false;
        _hasMore = false;
        _page = 0;
        _items.clear();
      }
    });
    List<Map>? got;
    bool more = false;
    int? code;
    try {
      final r = await marketRequest(_params(page)).timeout(marketTimeout);
      code = r['statusCode'] is int ? r['statusCode'] as int : int.tryParse('${r['statusCode']}');
      final b = r['body'];
      if (code == 200 && b is Map && b['status'] == 'success' && b['data'] is List) {
        got = (b['data'] as List).whereType<Map>().toList();
        more = b['has_more'] == 1 || b['has_more'] == true;
      }
    } catch (_) {}
    if (!mounted || gen != _gen) return;
    setState(() {
      _loading = false;
      _loaded = true;
      if (code == 404 || code == 403) {
        _off = true;
        return;
      }
      if (got == null) {
        _failed = true;
        return;
      }
      final seen = _items.map((e) => _rowId(e)).toSet();
      for (final e in got) {
        final id = _rowId(e);
        if (id.isEmpty || !seen.add(id)) continue;
        _items.add(e);
      }
      _hasMore = more;
      _page = page + 1;
    });
  }

  void _changed(String _) {
    _debounce?.cancel();
    _debounce = Timer(marketDebounce, () => _search(reset: true));
  }

  /// The row's own id; empty means the row is unusable and is not shown.
  String _rowId(Map i) {
    final p = i['product'] is Map ? i['product'] as Map : i;
    return '${i['post_id'] ?? p['post_id'] ?? p['product_id'] ?? i['id'] ?? p['id'] ?? ''}'.trim();
  }

  ({String title, String sub, String? image, String? chip}) _row(Map i) {
    final p = i['product'] is Map ? i['product'] as Map : i;
    final photos = i['photos'] is List && (i['photos'] as List).isNotEmpty ? (i['photos'] as List).first : null;
    final img = (photos is Map ? photos['source'] : null) ?? p['picture'] ?? p['thumbnail'] ?? p['image'];
    final imgS = img?.toString() ?? '';
    final chip = '${p['price_formatted'] ?? ''}';
    return (
      title: '${p['name'] ?? p['title'] ?? ''}',
      sub: ['${p['location'] ?? ''}', stripTags('${p['text'] ?? p['description'] ?? ''}')].where((e) => e.isNotEmpty).join(' · '),
      image: imgS.isEmpty ? null : imgS,
      chip: chip.isEmpty ? null : chip,
    );
  }

  List<Map<String, dynamic>> get _subs {
    if (_catParent == null) return const [];
    final parent = _cats.where((c) => c['category_id'] == _catParent || '${c['category_id']}' == '$_catParent');
    if (parent.isEmpty) return const [];
    return [for (final x in (parent.first['sub_categories'] as List? ?? [])) if (x is Map) Map<String, dynamic>.from(x)];
  }

  Widget _filters() {
    return Column(children: [
      Row(children: [
        Expanded(
          child: DropdownButtonFormField<String>(
            key: const Key('market_sort'),
            initialValue: _sort,
            decoration: InputDecoration(labelText: tr('Sort'), border: const OutlineInputBorder(), contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8)),
            items: [
              DropdownMenuItem(value: 'latest', child: Text(tr('Latest'))),
              DropdownMenuItem(value: 'price-low', child: Text(tr('Price: low to high'))),
              DropdownMenuItem(value: 'price-high', child: Text(tr('Price: high to low'))),
            ],
            onChanged: (v) => setState(() {
              _sort = v ?? 'latest';
              _search(reset: true);
            }),
          ),
        ),
        const SizedBox(width: 8),
        IconButton(
          key: const Key('market_filters_toggle'),
          icon: Icon(_filtersOpen ? Icons.filter_list_off : Icons.filter_list),
          onPressed: () => setState(() => _filtersOpen = !_filtersOpen),
        ),
      ]),
      if (_filtersOpen) ...[
        if (!_catsOff) ...[
          const SizedBox(height: 8),
          if (_catsFailed && _cats.isEmpty)
            Row(children: [
              Expanded(child: Text(tr('Could not load categories'), key: const Key('market_cats_error'))),
              TextButton(key: const Key('market_cats_retry'), onPressed: _loadCats, child: Text(tr('Retry'))),
            ])
          else
            Row(children: [
              Expanded(
                child: DropdownButtonFormField<int>(
                  key: const Key('market_category'),
                  initialValue: _catParent,
                  decoration: InputDecoration(labelText: tr('Category'), border: const OutlineInputBorder(), contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8)),
                  items: [
                    DropdownMenuItem(value: null, child: Text(tr('All'))),
                    for (final c in _cats)
                      DropdownMenuItem(value: c['category_id'] is int ? c['category_id'] as int : int.tryParse('${c['category_id']}'), child: Text('${c['category_name']}')),
                  ],
                  onChanged: (v) => setState(() {
                    _catParent = v;
                    _catSub = null;
                    _search(reset: true);
                  }),
                ),
              ),
              if (_subs.isNotEmpty) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: DropdownButtonFormField<int>(
                    key: const Key('market_subcategory'),
                    initialValue: _catSub,
                    decoration: InputDecoration(labelText: tr('Subcategory'), border: const OutlineInputBorder(), contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8)),
                    items: [
                      DropdownMenuItem(value: null, child: Text(tr('All'))),
                      for (final c in _subs)
                        DropdownMenuItem(value: c['category_id'] is int ? c['category_id'] as int : int.tryParse('${c['category_id']}'), child: Text('${c['category_name']}')),
                    ],
                    onChanged: (v) => setState(() {
                      _catSub = v;
                      _search(reset: true);
                    }),
                  ),
                ),
              ],
            ]),
        ],
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
            flex: 2,
            child: TextField(
              key: const Key('market_location'),
              controller: _location,
              decoration: InputDecoration(labelText: tr('Location'), border: const OutlineInputBorder(), isDense: true),
              onChanged: _changed,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              key: const Key('market_distance'),
              controller: _distance,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(labelText: tr('Distance'), border: const OutlineInputBorder(), isDense: true),
              onChanged: _changed,
            ),
          ),
        ]),
      ],
    ]);
  }

  Widget _body() {
    if (_off) {
      return Center(
          child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(tr('This section is not available'), key: const Key('market_off'), textAlign: TextAlign.center)));
    }
    if (_items.isEmpty) {
      if (_loading) return const Center(child: CircularProgressIndicator());
      if (_failed) {
        return Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(tr('Could not load. Check your connection and try again.'), key: const Key('market_error'), textAlign: TextAlign.center),
          const SizedBox(height: 8),
          OutlinedButton(key: const Key('market_retry'), onPressed: () => _search(reset: true), child: Text(tr('Retry'))),
        ]));
      }
      if (_loaded) {
        return EmptyState(
            key: const Key('market_empty'),
            icon: Icons.search_off,
            title: tr('No results'),
            hint: tr('Try another word or a wider area.'));
      }
      return const Center(child: CircularProgressIndicator());
    }
    return ListView.builder(
      key: const Key('market_list'),
      itemCount: _items.length + 1,
      itemBuilder: (context, index) {
        if (index == _items.length) {
          if (_hasMore) {
            if (_loading) return const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator()));
            return Padding(
                padding: const EdgeInsets.all(8),
                child: Center(child: TextButton(key: const Key('market_more'), onPressed: () => _search(), child: Text(tr('Load more')))));
          }
          return const SizedBox(height: 24);
        }
        final i = _items[index];
        final r = _row(i);
        final id = _rowId(i);
        return ListTile(
          key: Key('market_item_$id'),
          leading: r.image == null
              ? const CircleAvatar(child: Icon(Icons.sell_outlined, size: 18))
              : CircleAvatar(backgroundImage: CachedNetworkImageProvider(r.image!, maxWidth: 400)),
          title: Text(r.title, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: r.sub.isEmpty ? null : Text(r.sub, maxLines: 2, overflow: TextOverflow.ellipsis),
          trailing: r.chip == null ? null : Text(r.chip!, style: const TextStyle(fontWeight: FontWeight.w700)),
          onTap: RegExp(r'^[0-9]+$').hasMatch(id)
              ? () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => PostDetailScreen(postId: id)))
              : null,
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        actions: [
          IconButton(
            key: const Key('market_cart_open'),
            icon: const Icon(Icons.shopping_cart_outlined),
            tooltip: tr('Cart'),
            onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const CartScreen())),
          ),
        ],
        /* the site's page is titled «سوق المنتجات»; the search sits under that title, not in its
           place, which is how /market is laid out */
        title: Text(tr('Market page title')),
      ),
      body: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(children: [
          TextField(
            key: const Key('market_search'),
            controller: _input,
            textInputAction: TextInputAction.search,
            onChanged: _changed,
            decoration: InputDecoration(
                hintText: tr('Search the market'),
                prefixIcon: const Icon(Icons.search, size: 20),
                isDense: true,
                filled: true,
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(999),
                    borderSide: BorderSide.none)),
          ),
          const SizedBox(height: 8),
          _filters(),
          const SizedBox(height: 8),
          Expanded(child: _body()),
        ]),
      ),
    );
  }
}
