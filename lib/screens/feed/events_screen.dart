import 'package:easy_localization/easy_localization.dart';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../utilities/functions.dart';
import 'event_write_screen.dart';
import 'space_screen.dart';
import '../../common/app_tokens.dart';
import '../../widgets/acting_page_bar.dart';
import '../../widgets/empty_state.dart';

/// The site's own events section, carried over from GET events/list.
///
/// The page is the server's, not ours: the five views («اكتشف / سأتي إليها / مهتم / مدعو اليها /
/// مناسباتي»), the type filter («جميع الأنواع / حضورياً / مناسبة عبر الإنترنت») and the categories all
/// come back in the answer's `filters` and `words`, so a word the site changes changes here too.
///
/// Test seam: replaces the listing call.
Future<Map<String, dynamic>> Function(Map<String, String> query) eventsRequest =
    (query) async => Map<String, dynamic>.from(
        await sendAPIRequest('events/list', queryParameters: query));

/// POST user/connect {do, id}: the site's own route for interest and going, with an explicit action
/// rather than a toggle.
///
/// No `uid`: in the site's own `User::connect($do, $id, $uid)` the second person is only read by the
/// actions that act on someone else (invites, admin and member changes). The four event actions take
/// the member from the session, so sending a `uid` would name a person the route never looks at.
/// Test seam.
Future<Map<String, dynamic>> Function(String action, String eventId) eventConnectRequest =
    (action, eventId) async => Map<String, dynamic>.from(await sendAPIRequest('user/connect',
        method: 'POST',
        body: {'do': action, 'id': int.tryParse(eventId) ?? eventId}));

String _s(dynamic v) => v == null ? '' : decodeHtmlEntities(v.toString());

class EventRow {
  final String id;
  final String title;
  final String cover;
  final String start;
  final String end;
  final String place;
  final bool online;
  final String category;
  final int going;
  final int interested;
  final bool isGoing;
  final bool isInterested;

  /// The site's `page_name` for this row, empty for the person's own events.
  final String owner;

  const EventRow({
    required this.id,
    required this.title,
    required this.cover,
    required this.start,
    required this.end,
    required this.place,
    required this.online,
    required this.category,
    required this.going,
    required this.interested,
    this.isGoing = false,
    this.isInterested = false,
    this.owner = '',
  });

  static EventRow? from(dynamic row) {
    if (row is! Map) return null;
    final id = _s(row['event_id']).trim();
    if (id.isEmpty) return null;
    return EventRow(
      id: id,
      title: _s(row['title']).trim(),
      cover: _s(row['cover']).trim(),
      start: _s(row['start_date']).trim(),
      end: _s(row['end_date']).trim(),
      place: _s(row['place']).trim(),
      online: row['is_online'] == true || row['is_online'] == 1 || row['is_online'] == '1',
      category: _s(row['category_name']).trim(),
      going: int.tryParse(_s(row['going'])) ?? 0,
      interested: int.tryParse(_s(row['interested'])) ?? 0,
      isGoing: row['is_going'] == true || row['is_going'] == 1 || row['is_going'] == '1',
      isInterested: row['is_interested'] == true || row['is_interested'] == 1 || row['is_interested'] == '1',
      owner: _s(row['page_name']).trim(),
    );
  }
}

class EventsScreen extends ConsumerStatefulWidget {
  const EventsScreen({super.key, this.openEvent, this.imageBuilder});

  /// Test seam: opens one event. The default opens the app's event page for it.
  final void Function(BuildContext, EventRow)? openEvent;

  /// Test seam: draws a cover, so a frame test renders the real artwork offline.
  final Widget Function(String url)? imageBuilder;

  @override
  ConsumerState<EventsScreen> createState() => _EventsScreenState();
}

class _EventsScreenState extends ConsumerState<EventsScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 5, vsync: this);
  final Set<String> _busy = {};

  String _view = 'discover';
  String _type = 'all';
  String _category = '';
  List<(String, String)> _views = const [
    ('discover', 'Discover'),
    ('going', 'Going'),
    ('interested', 'Interested'),
    ('invited', 'Invited'),
    ('manage', 'My events'),
  ];
  List<(String, String)> _types = const [
    ('all', 'All types'),
    ('in_person', 'In person'),
    ('online', 'Online'),
  ];
  List<(String, String)> _categories = const [];
  List<EventRow> _items = const [];
  bool _loading = true;
  bool _failed = false;
  bool _hasMore = false;
  bool _more = false;
  String _empty = '';
  int _page = 1;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _load({bool append = false}) async {
    setState(() {
      if (append) {
        _more = true;
      } else {
        _loading = true;
        _failed = false;
        _page = 1;
      }
    });
    try {
      final r = await eventsRequest({
        'view': _view,
        if (_category.isNotEmpty) 'category_id': _category,
        if (_type.isNotEmpty) 'type': _type,
        'page': append ? '${_page + 1}' : '1',
      });
      final body = r['body'] is Map ? r['body'] as Map : const {};
      final d = body['data'] is Map ? body['data'] as Map : const {};
      final rows = (d['events'] as List?) ?? const [];
      final parsed = [for (final row in rows) EventRow.from(row)].whereType<EventRow>().toList();
      final filters = d['filters'] is Map ? d['filters'] as Map : const {};
      final words = d['words'] is Map ? d['words'] as Map : const {};
      final paging = d['paging'] is Map ? d['paging'] as Map : const {};

      List<(String, String)> pairs(dynamic list, String idKey, String nameKey) {
        final out = <(String, String)>[];
        if (list is List) {
          for (final x in list) {
            if (x is Map) {
              final id = _s(x[idKey]).trim();
              final n = _s(x[nameKey]).trim();
              if (id.isNotEmpty && n.isNotEmpty) out.add((id, n));
            }
          }
        }
        return out;
      }

      if (!mounted) return;
      setState(() {
        _items = append ? [..._items, ...parsed] : parsed;
        final vs = pairs(filters['views'], 'key', 'label');
        if (vs.isNotEmpty) _views = vs;
        final ts = pairs(filters['types'], 'key', 'label');
        if (ts.isNotEmpty) _types = ts;
        final cs = pairs(filters['categories'], 'category_id', 'name');
        if (cs.isNotEmpty) _categories = cs;
        _empty = _s(words['empty']);
        _hasMore = paging['has_more'] == true || paging['has_more'] == 1 || paging['has_more'] == '1';
        if (append) _page = _page + 1;
        _loading = false;
        _more = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _more = false;
        if (!append) _failed = true;
      });
    }
  }

  void _open(EventRow e) {
    final opener = widget.openEvent;
    if (opener != null) return opener(context, e);
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => SpaceScreen(type: 'event', id: e.id)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Events')),
        /* the site can create an event from this page; so can the app now */
        actions: [
          IconButton(
            key: const ValueKey('events_create'),
            tooltip: tr('Create event'),
            icon: const Icon(Icons.add),
            onPressed: () async {
              final made = await Navigator.of(context).push<bool>(
                  MaterialPageRoute(
                      builder: (_) => EventWriteScreen(
                          categories: [
                            for (final c in _categories) {'category_id': c.$1, 'category_name': c.$2}
                          ])));
              if (made == true) _load();
            },
          ),
        ],
        /* The tab strip is wider than the phone, so the last tab is cut mid-word at the edge and
           reads as a drawing mistake. It fades out instead, the same way the notification filters
           do, so the cut is a sign that the strip scrolls. */
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(kTextTabBarHeight),
          child: Builder(builder: (context) {
          final rtl = Directionality.of(context) == ui.TextDirection.rtl;
          return ShaderMask(
            shaderCallback: (rect) => LinearGradient(
              begin: rtl ? Alignment.centerRight : Alignment.centerLeft,
              end: rtl ? Alignment.centerLeft : Alignment.centerRight,
              colors: const [Colors.white, Colors.white, Colors.transparent],
              stops: const [0, 0.82, 0.97],
            ).createShader(rect),
            blendMode: BlendMode.dstIn,
            child: TabBar(
              controller: _tabs,
              isScrollable: true,
              onTap: (i) {
                setState(() => _view = _views[i].$1);
                _load();
              },
              tabs: [
                for (final v in _views)
                  Tab(key: Key('events_tab_${v.$1}'), text: tr(v.$2)),
              ],
            ),
          );
        }),
        ),
      ),
      body: Column(children: [
        const ActingPageBar(),
        SizedBox(
          height: 44,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            children: [
              for (final t in _types)
                Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: ChoiceChip(
                    key: Key('events_type_${t.$1}'),
                    /* the app speaks Arabic: the chip's word comes from the translations */
                    label: Text(tr(t.$2)),
                    selected: _type == t.$1,
                    onSelected: (_) {
                      setState(() => _type = t.$1);
                      _load();
                    },
                  ),
                ),
            ],
          ),
        ),
        if (_categories.isNotEmpty)
          SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              children: [
                _catChip('', tr('All')),
                for (final c in _categories) _catChip(c.$1, c.$2),
              ],
            ),
          ),
        Expanded(child: _body()),
      ]),
    );
  }

  Widget _catChip(String id, String label) => Padding(
        padding: const EdgeInsets.only(left: 6),
        child: ChoiceChip(
          key: Key('events_category_${id.isEmpty ? 'all' : id}'),
          label: Text(label),
          selected: _category == id,
          onSelected: (_) {
            setState(() => _category = id);
            _load();
          },
        ),
      );

  Widget _action(EventRow e, String kind, String label, bool on) {
    final busy = _busy.contains('${e.id}:$kind');
    return GestureDetector(
      key: Key('event_${kind}_${e.id}'),
      onTap: busy ? null : () => _act(e, kind),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: on ? context.tokens.brand : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
          /* the off state used a black border and near-black text, which is invisible on the
             night theme the site ships as its default */
          border: Border.all(color: on ? context.tokens.brand : context.tokens.border),
        ),
        /* the filled background is the state; a tick glyph after an Arabic word renders as a
           stray mark in the app's font, so there is none */
        child: Text(label,
            style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: on ? context.tokens.onBrand : context.tokens.textPrimary)),
      ),
    );
  }

  Future<void> _act(EventRow e, String kind) async {
    final key = '${e.id}:$kind';
    setState(() => _busy.add(key));
    try {
      final on = kind == 'interest' ? e.isInterested : e.isGoing;
      final action = kind == 'interest'
          ? (on ? 'event-uninterest' : 'event-interest')
          : (on ? 'event-ungo' : 'event-go');
      await eventConnectRequest(action, e.id);
      /* the answer carries no state, so the list is what says where the event now stands */
      await _load();
    } catch (_) {
      /* nothing is claimed: the row keeps the state the site last gave */
    } finally {
      if (mounted) setState(() => _busy.remove(key));
    }
  }

  Widget _body() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_failed) {
      return Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(tr('Could not load. Try again later.'), key: const Key('events_error')),
        const SizedBox(height: 8),
        OutlinedButton(
            key: const Key('events_retry'), onPressed: () => _load(), child: Text(tr('Retry'))),
      ]));
    }
    if (_items.isEmpty) {
      return EmptyState(
          key: const Key('events_empty'),
          icon: Icons.event_outlined,
          title: _empty.isEmpty ? tr('There is nothing to show') : _empty);
    }
    return ListView.builder(
      key: const Key('events_list'),
      padding: const EdgeInsets.all(16),
      itemCount: _items.length + (_hasMore ? 1 : 0),
      itemBuilder: (context, i) {
        if (i == _items.length) {
          if (_more) return const Center(child: CircularProgressIndicator());
          return Center(
              child: TextButton(
                  key: const Key('events_more'),
                  onPressed: () => _load(append: true),
                  child: Text(tr('See more'))));
        }
        final e = _items[i];
        return Card(
          key: Key('event_${e.id}'),
          clipBehavior: Clip.antiAlias,
          margin: const EdgeInsets.only(bottom: 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          child: InkWell(
            onTap: () => _open(e),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              SizedBox(
                height: 150,
                child: e.cover.isEmpty
                    ? Container(color: Colors.black12, child: const Icon(Icons.event))
                    : (widget.imageBuilder?.call(e.cover) ??
                        Image.network(e.cover, fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => Container(
                                color: Colors.black12, child: const Icon(Icons.event)))),
              ),
              Padding(
                padding: const EdgeInsets.all(10),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(e.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                  const SizedBox(height: 6),
                  /* the site's own card is exactly this: the cover, the title and the interested
                     count with its word («0 مهتم»), linking to the event. It draws no date, place
                     or category, so neither does this one. */
                  Text('${e.interested} ${tr('Interested')}',
                      key: Key('event_interested_${e.id}'),
                      style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
                  /* whose event it is, from the site's own page_name; empty means the person's own */
                  Text(e.owner.isEmpty ? tr('Mine') : e.owner,
                      key: Key('event_owner_${e.id}'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11.5, color: Theme.of(context).colorScheme.onSurfaceVariant)),
                  const SizedBox(height: 8),
                  /* the site's own two controls. They do not toggle on the server: the client posts
                     the explicit action and the list is read again, which is also how the card leaves
                     Discover once it is joined. */
                  Row(children: [
                    _action(e, 'interest', tr('Interested'), e.isInterested),
                    const SizedBox(width: 8),
                    _action(e, 'go', tr('Going'), e.isGoing),
                  ]),
                ]),
              ),
            ]),
          ),
        );
      },
    );
  }
}
