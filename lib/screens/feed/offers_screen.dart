import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../utilities/functions.dart';
import 'explore_screen.dart' show ExploreScreen;

/// The site's own offers page (/offers), not a feed tab: its title and subtitle, its search, its
/// eleven categories with the ids its own URLs carry, and its three sorts.
///
/// The list is the site's own `feed/posts?filter=offer`, which accepts `category_id` and `sort`
/// (proven live as 194). Each card is the app's existing offer card, and opening one opens the post.
///
/// Test seam: replaces the listing call.
Future<Map<String, dynamic>> Function(Map<String, String> query) offersRequest =
    (query) async => Map<String, dynamic>.from(
        await sendAPIRequest('feed/posts', queryParameters: query));

String _s(dynamic v) => v == null ? '' : decodeHtmlEntities(v.toString());

class OfferRow {
  final String id;
  final String title;
  final String sub;
  final String chip;
  final String image;

  const OfferRow({required this.id, this.title = '', this.sub = '', this.chip = '', this.image = ''});

  static OfferRow? from(dynamic row) {
    if (row is! Map) return null;
    final id = _s(row['post_id']).trim();
    if (id.isEmpty) return null;
    final offer = row['offer'] is Map ? row['offer'] as Map : const {};
    final photos = row['photos'] is List ? row['photos'] as List : const [];
    return OfferRow(
      id: id,
      title: _s(offer['title'] ?? row['text_plain']).trim(),
      sub: _s(offer['location'] ?? offer['text']).trim(),
      chip: _s(offer['price_formatted'] ?? offer['price']).trim(),
      image: photos.isEmpty ? '' : _s(photos.first is Map ? (photos.first as Map)['source'] : photos.first),
    );
  }
}

class OffersScreen extends StatefulWidget {
  const OffersScreen({super.key, this.openOffer, this.imageBuilder});

  final void Function(BuildContext, OfferRow)? openOffer;
  final Widget Function(String url)? imageBuilder;

  @override
  State<OffersScreen> createState() => _OffersScreenState();
}

class _OffersScreenState extends State<OffersScreen> {
  /* the site's own category ids, from /offers/category/<id>/<name> */
  static const _categories = <(String, String)>[
    ('1', 'الملابس والإكسسوارات'),
    ('2', 'السيارات والمركبات'),
    ('3', 'مستلزمات الأطفال'),
    ('4', 'منتجات وخدمات التجميل'),
    ('5', 'الحواسيب والملحقات'),
    ('6', 'الإلكترونيات'),
    ('7', 'خدمات التعارف'),
    ('8', 'الخدمات المالية'),
    ('9', 'الهدايا والمناسبات'),
    ('10', 'المنزل والحديقة'),
    ('11', 'أخرى'),
  ];
  static const _sorts = <(String, String)>[
    ('latest', 'الأحدث'),
    ('expire-soon', 'تنتهي قريبا'),
    ('expire-latest', 'أحدث انتهاء'),
  ];

  String _category = '';
  String _sort = 'latest';
  List<OfferRow> _items = const [];
  bool _loading = true;
  bool _error = false;
  bool _hasMore = false;
  int _page = 1;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool append = false}) async {
    setState(() {
      if (append) {
        // keep what is on screen while the next page comes
      } else {
        _loading = true;
        _error = false;
        _page = 1;
      }
    });
    try {
      final r = await offersRequest({
        'filter': 'offer',
        if (_category.isNotEmpty) 'category_id': _category,
        if (_sort.isNotEmpty) 'sort': _sort,
        'page': append ? '${_page + 1}' : '1',
      });
      final body = r['body'] is Map ? r['body'] as Map : const {};
      final rows = (body['data'] as List?) ?? const [];
      final parsed = [for (final row in rows) OfferRow.from(row)].whereType<OfferRow>().toList();
      if (!mounted) return;
      setState(() {
        _items = append ? [..._items, ...parsed] : parsed;
        _hasMore = body['has_more'] == true;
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

  void _open(OfferRow o) {
    final opener = widget.openOffer;
    if (opener != null) return opener(context, o);
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => const ExploreScreen(initialTab: 'offer')));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('Offers'))),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: Text(tr('Discover the latest offers'),
                key: const Key('offers_subtitle'),
                style: const TextStyle(fontSize: 13, color: Colors.grey)),
          ),
        ),
        SizedBox(
          height: 40,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            children: [
              _chip('', tr('All')),
              for (final c in _categories) _chip(c.$1, c.$2),
            ],
          ),
        ),
        SizedBox(
          height: 40,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            children: [
              for (final s in _sorts)
                Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: ChoiceChip(
                    key: Key('offers_sort_${s.$1}'),
                    label: Text(s.$2),
                    selected: _sort == s.$1,
                    onSelected: (_) {
                      setState(() => _sort = s.$1);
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

  Widget _chip(String id, String label) => Padding(
        padding: const EdgeInsets.only(left: 6),
        child: ChoiceChip(
          key: Key('offers_chip_${id.isEmpty ? 'all' : id}'),
          label: Text(label),
          selected: _category == id,
          onSelected: (_) {
            setState(() => _category = id);
            _load();
          },
        ),
      );

  Widget _body() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error) {
      return Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(tr('Could not load. Try again later.'), key: const Key('offers_error')),
        const SizedBox(height: 8),
        OutlinedButton(key: const Key('offers_retry'), onPressed: () => _load(), child: Text(tr('Retry'))),
      ]));
    }
    if (_items.isEmpty) {
      return Center(child: Text(tr('No results'), key: const Key('offers_empty')));
    }
    return ListView.builder(
      key: const Key('offers_list'),
      padding: const EdgeInsets.all(10),
      itemCount: _items.length + (_hasMore ? 1 : 0),
      itemBuilder: (context, i) {
        if (i == _items.length) {
          return Center(
              child: TextButton(
                  key: const Key('offers_more'),
                  onPressed: () => _load(append: true),
                  child: Text(tr('Show more'))));
        }
        final o = _items[i];
        return Card(
          key: Key('offer_${o.id}'),
          clipBehavior: Clip.antiAlias,
          margin: const EdgeInsets.only(bottom: 12),
          child: InkWell(
            onTap: () => _open(o),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (o.image.isNotEmpty)
                AspectRatio(
                  aspectRatio: 16 / 9,
                  child: widget.imageBuilder?.call(o.image) ??
                      Image.network(o.image, fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => const SizedBox()),
                ),
              Padding(
                padding: const EdgeInsets.all(12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (o.chip.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Chip(label: Text(o.chip), visualDensity: VisualDensity.compact),
                    ),
                  Text(o.title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                  if (o.sub.isNotEmpty)
                    Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(o.sub, maxLines: 2, overflow: TextOverflow.ellipsis)),
                ]),
              ),
            ]),
          ),
        );
      },
    );
  }
}
