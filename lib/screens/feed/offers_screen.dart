import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../utilities/functions.dart';
import '../../utilities/module_flags.dart' show ModuleFlags, moduleFlagsReader;
import 'course_write_screen.dart' show CourseWriteScreen;
import 'job_write_screen.dart' show JobWriteScreen;
import 'offer_write_screen.dart' show OfferWriteScreen;
import 'post_detail_screen.dart' show PostDetailScreen;
import '../../widgets/empty_state.dart';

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

  /// The site says this viewer may edit and delete this post (`manage_post`).
  final bool manage;

  /// The row's own object for this listing: `job`, `course` or `offer`. It is what the edit form
  /// prefills from, so nothing has to be fetched again to open it.
  final Map detail;

  const OfferRow({required this.id, this.title = '', this.sub = '', this.chip = '', this.image = '', this.manage = false, this.detail = const {}});

  static OfferRow? from(dynamic row, {String detailKey = 'offer'}) {
    if (row is! Map) return null;
    final id = _s(row['post_id']).trim();
    if (id.isEmpty) return null;
    final detail = row[detailKey] is Map ? Map<String, dynamic>.from(row[detailKey] as Map) : const <String, dynamic>{};
    final offer = row['offer'] is Map ? row['offer'] as Map : const {};
    final photos = row['photos'] is List ? row['photos'] as List : const [];
    /* the money on the card: the site's own formatted price when it sends one, the fees of a
       course, or a job's salary range in the shape the site's own job card prints it */
    var chip = _s(detail['price_formatted'] ?? detail['fees'] ?? offer['price_formatted'] ?? offer['price']).trim();
    if (chip.isEmpty && detailKey == 'job' && _s(detail['salary_minimum']).isNotEmpty) {
      final cur = detail['salary_minimum_currency'];
      chip = '${_s(detail['salary_minimum'])}-${_s(detail['salary_maximum'])} '
          '${_s(cur is Map ? cur['code'] : cur)}/${_s(detail['pay_salary_per_meta'])}';
    }
    return OfferRow(
      id: id,
      title: _s(detail['title'] ?? detail['meta_title'] ?? offer['title'] ?? row['text_plain']).trim(),
      sub: _s(detail['location'] ?? offer['location'] ?? offer['text'] ?? detail['description']).trim(),
      chip: chip,
      image: photos.isEmpty ? '' : _s(photos.first is Map ? (photos.first as Map)['source'] : photos.first),
      manage: isTrue(row['manage_post']),
      detail: detail,
    );
  }
}

/// One of the site's listing pages that share a shape: a title, a subtitle, a category row with the
/// ids the site's own URLs carry, a sort row, and `feed/posts?filter=<filter>` behind them. Offers,
/// jobs and courses are the same page on the site, so they are the same screen here.
class SectionListScreen extends StatefulWidget {
  const SectionListScreen({
    super.key,
    required this.titleKey,
    required this.subtitleKey,
    required this.filter,
    required this.categories,
    required this.sorts,
    required this.keyPrefix,
    this.openOffer,
    this.imageBuilder,
    this.canCreate = false,
  });

  /// Offer creation is offered here (the offers page only): the site's own route decides whether
  /// this account may, and its refusal is shown in its own words.
  final bool canCreate;

  final String titleKey;
  final String subtitleKey;
  final String filter;
  final List<(String, String)> categories;
  final List<(String, String)> sorts;
  final String keyPrefix;

  final void Function(BuildContext, OfferRow)? openOffer;
  final Widget Function(String url)? imageBuilder;

  @override
  State<SectionListScreen> createState() => _SectionListScreenState();
}

/// The site's own offers page (/offers).
class OffersScreen extends StatelessWidget {
  const OffersScreen({super.key});

  static const categories = <(String, String)>[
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

  static const sorts = <(String, String)>[
    ('latest', 'الأحدث'),
    ('expire-soon', 'تنتهي قريبا'),
    ('expire-latest', 'أحدث انتهاء'),
  ];

  @override
  Widget build(BuildContext context) => const SectionListScreen(
        titleKey: 'Offers',
        subtitleKey: 'Discover the latest offers',
        filter: 'offer',
        categories: categories,
        sorts: sorts,
        keyPrefix: 'offers',
        canCreate: true,
      );
}

/// The site's own jobs page (/jobs): the same shape, its own words and its own category list.
class JobsScreen extends StatelessWidget {
  const JobsScreen({super.key});

  static const categories = <(String, String)>[
    ('1', 'الإدارة والمكتب'),
    ('2', 'الفن والتصميم'),
    ('3', 'العمليات التجارية'),
    ('4', 'التنظيف والمرافق'),
    ('5', 'المجتمع والخدمات الاجتماعية'),
    ('6', 'الحاسوب والبيانات'),
    ('7', 'البناء والتعدين'),
    ('8', 'التعليم'),
    ('9', 'الزراعة والغابات'),
    ('10', 'الرعاية الصحية'),
    ('11', 'التركيب والصيانة والإصلاح'),
    ('12', 'القانون'),
    ('13', 'الإدارة'),
    ('14', 'التصنيع'),
    ('15', 'الإعلام والاتصال'),
  ];

  @override
  Widget build(BuildContext context) => const SectionListScreen(
        titleKey: 'Jobs',
        subtitleKey: 'Discover the latest jobs',
        filter: 'job',
        categories: categories,
        sorts: OffersScreen.sorts,
        keyPrefix: 'jobs',
      );
}

/// The site's own courses page (/courses), same shape again.
class CoursesScreen extends StatelessWidget {
  const CoursesScreen({super.key});

  @override
  Widget build(BuildContext context) => const SectionListScreen(
        titleKey: 'Courses',
        subtitleKey: 'Discover the latest courses',
        filter: 'course',
        categories: JobsScreen.categories,
        sorts: OffersScreen.sorts,
        keyPrefix: 'courses',
      );
}

class _SectionListScreenState extends State<SectionListScreen> {
  String _category = '';
  String _sort = 'latest';
  List<OfferRow> _items = const [];
  bool _loading = true;
  bool _error = false;
  bool _hasMore = false;
  int _page = 1;
  ModuleFlags? _flags;

  @override
  void initState() {
    super.initState();
    _load();
    if (widget.canCreate) _loadFlags();
  }

  /// The site's own switches decide whether creating an offer is offered here, and its own
  /// category list is what the form offers.
  Future<void> _loadFlags() async {
    final f = await moduleFlagsReader();
    if (f != null && mounted) setState(() => _flags = f);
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
        'filter': widget.filter,
        if (_category.isNotEmpty) 'category_id': _category,
        if (_sort.isNotEmpty) 'sort': _sort,
        'page': append ? '${_page + 1}' : '1',
      });
      final body = r['body'] is Map ? r['body'] as Map : const {};
      final rows = (body['data'] as List?) ?? const [];
      final parsed = [for (final row in rows) OfferRow.from(row, detailKey: widget.filter)].whereType<OfferRow>().toList();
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
    /* the row opens its own post, whatever the listing is: the offers tab used to open here for a
       job or a course too, so tapping a job showed offers instead of the job */
    Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => PostDetailScreen(postId: o.id)));
  }

  /// A job or a course the viewer owns can be edited and deleted from its own row, the way the
  /// site's own listing offers it. The delete is the post delete the app already uses; the edit
  /// opens the same form that publishes, prefilled from the row's own object.
  bool get _manageable => widget.filter == 'job' || widget.filter == 'course' || widget.filter == 'offer';

  Future<({List<Map> cats, List<Map> curs})?> _editOptions() async {
    try {
      final r = await sendAPIRequest('feed/modules');
      final d = r['statusCode'] == 200 ? r['body']['data'] : null;
      if (d == null) return null;
      final key = widget.filter == 'job' ? 'job_categories' : 'course_categories';
      final cats = [for (final x in (d[key] as List? ?? [])) Map.from(x as Map)];
      final curs = [for (final x in (d['currencies'] as List? ?? [])) Map.from(x as Map)];
      if (cats.isEmpty || curs.isEmpty) return null;
      return (cats: cats, curs: curs);
    } catch (_) {
      return null;
    }
  }

  Future<void> _editItem(OfferRow o) async {
    /* an offer edits in its own form: the site's `offer` object on the row is what it prefills from */
    if (widget.filter == 'offer') {
      final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(
          builder: (_) => OfferWriteScreen(existing: o.detail, postId: o.id)));
      if (saved == true && mounted) await _load();
      return;
    }
    final options = await _editOptions();
    if (!mounted) return;
    if (options == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Could not load. Try again later.'))));
      return;
    }
    final screen = widget.filter == 'job'
        ? JobWriteScreen(categories: options.cats, currencies: options.curs, existing: o.detail, postId: o.id)
        : CourseWriteScreen(categories: options.cats, currencies: options.curs, existing: o.detail, postId: o.id);
    final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => screen));
    if (saved == true && mounted) await _load();
  }

  Future<void> _deleteItem(OfferRow o) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Delete post')),
        content: Text(tr('Delete this post? This cannot be undone.')),
        actions: [
          TextButton(key: const ValueKey('row_delete_no'), onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Cancel'))),
          FilledButton(key: const ValueKey('row_delete_yes'), onPressed: () => Navigator.pop(ctx, true), child: Text(tr('Delete'))),
        ],
      ),
    );
    if (yes != true) return;
    String? error;
    try {
      /* an offer has its own delete route; jobs and courses are plain posts */
      final r = await sendAPIRequest(widget.filter == 'offer' ? 'feed/offer/delete' : 'feed/post/delete',
          method: 'POST', body: {'id': o.id});
      if (r['statusCode'] == 200) {
        if (mounted) setState(() => _items = _items.where((e) => e.id != o.id).toList());
        return;
      }
      final b = r['body'];
      error = (b is Map ? (b['message'] ?? b['error']) : null)?.toString() ?? tr('Could not delete the post');
    } catch (_) {
      error = tr('Could not delete the post');
    }
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('Offers'))),
      floatingActionButton: widget.canCreate && _flags?.mayCreateOffer == true
          ? FloatingActionButton.extended(
              key: const ValueKey('offers_create'),
              heroTag: 'offers_create',
              icon: const Icon(Icons.local_offer_outlined),
              label: Text(tr('Create an offer')),
              onPressed: () async {
                final fromSite = _flags?.offerCategories ?? const [];
                final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(
                    builder: (_) => OfferWriteScreen(
                        categories: fromSite.isNotEmpty
                            ? fromSite
                            : [for (final c in OffersScreen.categories) {'id': c.$1, 'name': c.$2}])));
                if (ok == true && mounted) await _load();
              },
            )
          : null,
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: Text(tr(widget.subtitleKey),
                key: Key('${widget.keyPrefix}_subtitle'),
                style: TextStyle(fontSize: 13, color: Theme.of(context).colorScheme.onSurfaceVariant)),
          ),
        ),
        SizedBox(
          height: 40,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            children: [
              _chip('', tr('All')),
              for (final c in widget.categories) _chip(c.$1, c.$2),
            ],
          ),
        ),
        SizedBox(
          height: 40,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            children: [
              for (final s in widget.sorts)
                Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: ChoiceChip(
                    key: Key('${widget.keyPrefix}_sort_${s.$1}'),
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
          key: Key('${widget.keyPrefix}_chip_${id.isEmpty ? 'all' : id}'),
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
        Text(tr('Could not load. Try again later.'), key: Key('${widget.keyPrefix}_error')),
        const SizedBox(height: 8),
        OutlinedButton(key: Key('${widget.keyPrefix}_retry'), onPressed: () => _load(), child: Text(tr('Retry'))),
      ]));
    }
    if (_items.isEmpty) {
      return EmptyState(
          key: Key('${widget.keyPrefix}_empty'),
          icon: Icons.search_off,
          title: tr('No results'));
    }
    return ListView.builder(
      key: Key('${widget.keyPrefix}_list'),
      padding: const EdgeInsets.all(10),
      itemCount: _items.length + (_hasMore ? 1 : 0),
      itemBuilder: (context, i) {
        if (i == _items.length) {
          return Center(
              child: TextButton(
                  key: Key('${widget.keyPrefix}_more'),
                  onPressed: () => _load(append: true),
                  child: Text(tr('Show more'))));
        }
        final o = _items[i];
        return Card(
          key: Key('offer_${o.id}'),
          clipBehavior: Clip.antiAlias,
          margin: const EdgeInsets.only(bottom: 12),
          child: Stack(children: [
            InkWell(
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
            if (_manageable && o.manage)
              PositionedDirectional(
                top: 2,
                end: 2,
                child: Material(
                  color: Colors.black38,
                  shape: const CircleBorder(),
                  child: PopupMenuButton<String>(
                    key: Key('${widget.keyPrefix}_menu_${o.id}'),
                    icon: const Icon(Icons.more_vert, size: 18, color: Colors.white),
                    onSelected: (v) => v == 'edit' ? _editItem(o) : _deleteItem(o),
                    itemBuilder: (_) => [
                      PopupMenuItem(value: 'edit', key: Key('${widget.keyPrefix}_edit_${o.id}'), child: Text(tr('Edit post'))),
                      PopupMenuItem(value: 'delete', key: Key('${widget.keyPrefix}_delete_${o.id}'), child: Text(tr('Delete post'))),
                    ],
                  ),
                ),
              ),
          ]),
        );
      },
    );
  }
}
