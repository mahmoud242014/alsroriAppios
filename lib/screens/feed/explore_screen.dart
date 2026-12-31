import 'dart:ui' as ui;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'ad_campaign_screens.dart' show setWalletCaps;
import 'money_gifts.dart' show MoneyStatus, moneyStatusProvider;
import 'wallet_actions.dart';
import 'wallet_overview.dart';
import 'wallet_summary_screen.dart' show WalletSummary, WalletLine;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../utilities/functions.dart';
import '../../utilities/money_text.dart';
import '../../utilities/status_text.dart';
import '../../widgets/post_engagement.dart';
import 'apply_screen.dart';
import 'blog_write_screen.dart';
import 'job_write_screen.dart';
import 'course_write_screen.dart';
import 'market_browse_screen.dart';
import 'product_write_screen.dart';
import 'forums_screen.dart';
import 'merits_screen.dart';
import 'media_library_screen.dart';
import 'live_tab.dart';

/// Read-only browsing of the site's content types that live in the newsfeed
/// API (`feed/posts?filter=`): blogs, market, jobs, courses, funding, offers
/// and polls.
///
/// Four tabs are gone on purpose: `filter=movies`, `filter=forums`, `filter=merits` and `filter=wallet`
/// answer 400 on the site (proven live as 194), so a tab carrying them drew an error where the site
/// has a page. Forums and movies now have their own screens and routes; the wallet has its own
/// summary screen in the drawer. Job apply and course enroll are in the app; buying, donating and claiming are NOT.
const _tabs = <List<String>>[
  ['live', 'Live'],
  ['article', 'Blogs'],
  /* the site's own page for this list is titled «سوق المنتجات», not «السوق» */
  ['product', 'Market page title'],
  ['job', 'Jobs'],
  ['course', 'Courses'],
  ['funding', 'Funding'],
  ['offer', 'Offers'],
  ['poll', 'Polls'],




];

String _s(dynamic v) => v == null ? '' : decodeHtml(v.toString());

String stripTags(String html) => decodeHtml(html
    .replaceAll(RegExp(r'<br\s*/?>|</p>|</div>|</li>', caseSensitive: false), '\n')
    .replaceAll(RegExp(r'<[^>]*>'), '')
    .replaceAll(RegExp(r'\n{3,}'), '\n\n')
    .trim());

class ExploreScreen extends StatelessWidget {
  /// Optional tab filter key (e.g. 'wallet', 'merits') to open on that tab;
  /// used when a notification deep-links to a hosted tab.
  final String initialTab;
  const ExploreScreen({super.key, this.initialTab = ''});

  @override
  Widget build(BuildContext context) {
    final initial = _tabs.indexWhere((t) => t[0] == initialTab);
    return DefaultTabController(
      length: _tabs.length,
      initialIndex: initial < 0 ? 0 : initial,
      child: Scaffold(
        appBar: AppBar(
          title: Text(tr('Explore')),
          bottom: TabBar(isScrollable: true, tabs: [for (final t in _tabs) Tab(text: tr(t[1]))]),
        ),
        body: TabBarView(children: [
            for (final t in _tabs)
              t[0] == 'live'
                  ? const LiveTabPage()
                  : t[0] == 'wallet'
                      ? const WalletTab()
                      : t[0] == 'merits'
                          ? const MeritsTab()
                          : t[0] == 'forums'
                              ? const ForumsTab()
                              : t[0] == 'movies'
                                  ? const MoviesTab()
                                  : _ExploreList(filter: t[0])
          ]),
      ),
    );
  }
}

class _ExploreList extends StatefulWidget {
  final String filter;
  const _ExploreList({required this.filter});

  @override
  State<_ExploreList> createState() => _ExploreListState();
}

class _ExploreListState extends State<_ExploreList> with AutomaticKeepAliveClientMixin {
  final _items = <dynamic>[];
  bool _loaded = false, _more = false, _busy = false, _err = false;
  int _page = 0;
  List<Map> _blogCats = [];
  List<Map> _jobCats = [], _courseCats = [], _marketCats = [], _currencies = [];

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _fetch(reset: true);
    if (widget.filter == 'article' || widget.filter == 'job' || widget.filter == 'course' || widget.filter == 'product') _loadBlogRights();
  }

  /// Only offered when the site says this user may write blogs and blogs are free
  /// (a paid-blogs site would charge the wallet, which the app never does).
  Future<void> _loadBlogRights() async {
    try {
      final r = await sendAPIRequest('feed/modules');
      final d = r['statusCode'] == 200 ? r['body']['data'] : null;
      if (d == null || !mounted) return;
      if (widget.filter == 'job' && d['jobs_enabled'] == 1 && d['can_create_jobs'] == 1 && d['paid_jobs_enabled'] != 1 && d['job_custom_fields_blocking'] != 1) {
        final cats = [for (final x in (d['job_categories'] as List? ?? [])) Map.from(x as Map)];
        final curs = [for (final x in (d['currencies'] as List? ?? [])) Map.from(x as Map)];
        if (cats.isNotEmpty && curs.isNotEmpty) setState(() {
          _jobCats = cats;
          _currencies = curs;
        });
      }
      if (widget.filter == 'course' && d['courses_enabled'] == 1 && d['can_create_courses'] == 1 && d['paid_courses_enabled'] != 1 && d['course_custom_fields_blocking'] != 1) {
        final cats = [for (final x in (d['course_categories'] as List? ?? [])) Map.from(x as Map)];
        final curs = [for (final x in (d['currencies'] as List? ?? [])) Map.from(x as Map)];
        if (cats.isNotEmpty && curs.isNotEmpty) setState(() {
          _courseCats = cats;
          _currencies = curs;
        });
      }
      if (widget.filter == 'product' && d['can_sell_products'] == 1 && d['product_custom_fields_blocking'] != 1) {
        final cats = [for (final x in (d['market_categories'] as List? ?? [])) Map.from(x as Map)];
        if (cats.isNotEmpty) setState(() => _marketCats = cats);
      }
      if (widget.filter == 'article' && d['blogs_enabled'] == 1 && d['can_write_blogs'] == 1 && d['paid_blogs_enabled'] != 1) {
        final cats = [for (final x in (d['blog_categories'] as List? ?? [])) Map.from(x as Map)];
        if (cats.isNotEmpty) setState(() => _blogCats = cats);
      }
    } catch (_) {}
  }

  Future<void> _fetch({bool reset = false}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _err = false;
    });
    final page = reset ? 0 : _page + 1;
    try {
      final r = await sendAPIRequest('feed/posts', queryParameters: {'filter': widget.filter, if (page > 0) 'offset': '$page'});
      if (r['statusCode'] != 200) throw 'error';
      final got = List<dynamic>.from(r['body']['data'] ?? []);
      if (reset) _items.clear();
      final seen = _items.map((e) => (e as Map)['post_id'].toString()).toSet();
      _items.addAll(got.where((e) => !seen.contains((e as Map)['post_id'].toString())));
      _page = page;
      _more = r['body']['has_more'] == true && got.isNotEmpty;
      _loaded = true;
    } catch (_) {
      _err = true;
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (!_loaded) {
      return Center(child: _err ? TextButton(onPressed: () => _fetch(reset: true), child: Text(tr('Retry'))) : const CircularProgressIndicator());
    }
    final list = RefreshIndicator(
      onRefresh: () => _fetch(reset: true),
      child: _items.isEmpty
          ? ListView(children: [const SizedBox(height: 120), Center(child: Text(tr('Nothing here yet')))])
          : ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: _items.length + 1,
              itemBuilder: (_, i) {
                if (i < _items.length) return _card(context, widget.filter, Map.from(_items[i] as Map));
                if (_err) return Center(child: TextButton(onPressed: _fetch, child: Text(tr('Retry'))));
                if (!_more) return const SizedBox(height: 24);
                return Center(child: TextButton(onPressed: _busy ? null : _fetch, child: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : Text(tr('Load more'))));
              },
            ),
    );
    if (widget.filter == 'job' && _jobCats.isNotEmpty) {
      return Stack(children: [
        list,
        Positioned(
          right: 16,
          bottom: 16,
          child: FloatingActionButton.extended(
            key: const ValueKey('post-job'),
            icon: const Icon(Icons.work),
            label: Text(tr('Post a job')),
            onPressed: () async {
              final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => JobWriteScreen(categories: _jobCats, currencies: _currencies)));
              if (ok == true) _fetch(reset: true);
            },
          ),
        ),
      ]);
    }
    if (widget.filter == 'product') {
      return Stack(children: [
        list,
        PositionedDirectional(
          start: 16,
          bottom: 16,
          child: FloatingActionButton.extended(
            key: const ValueKey('browse-market'),
            heroTag: 'browse-market',
            icon: const Icon(Icons.manage_search),
            label: Text(tr('Search & filter')),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const MarketBrowseScreen())),
          ),
        ),
        if (_marketCats.isNotEmpty)
          PositionedDirectional(
            end: 16,
            bottom: 16,
            child: FloatingActionButton.extended(
              key: const ValueKey('add-product'),
              heroTag: 'add-product',
              icon: const Icon(Icons.sell),
              label: Text(tr('Add a product')),
              onPressed: () async {
                final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => ProductWriteScreen(categories: _marketCats)));
                if (ok == true) _fetch(reset: true);
              },
            ),
          ),
      ]);
    }
    if (widget.filter == 'course' && _courseCats.isNotEmpty) {
      return Stack(children: [
        list,
        Positioned(
          right: 16,
          bottom: 16,
          child: FloatingActionButton.extended(
            key: const ValueKey('add-course'),
            icon: const Icon(Icons.school),
            label: Text(tr('Add a course')),
            onPressed: () async {
              final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => CourseWriteScreen(categories: _courseCats, currencies: _currencies)));
              if (ok == true) _fetch(reset: true);
            },
          ),
        ),
      ]);
    }
    if (_blogCats.isEmpty) return list;
    return Stack(children: [
      list,
      Positioned(
        right: 16,
        bottom: 16,
        child: FloatingActionButton.extended(
          key: const ValueKey('write-article'),
          icon: const Icon(Icons.edit),
          label: Text(tr('Write article')),
          onPressed: () async {
            final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => BlogWriteScreen(categories: _blogCats)));
            if (ok == true) _fetch(reset: true);
          },
        ),
      ),
    ]);
  }
}

Map _m(Map p, String k) => p[k] is Map ? p[k] as Map : {};

({String title, String sub, String? image, String? chip}) _summary(String filter, Map p) {
  switch (filter) {
    case 'article':
      final b = _m(p, 'blog');
      return (title: _s(b['title']), sub: stripTags(_s(b['text'])), image: _img(b['cover']), chip: _s(b['category_name']));
    case 'product':
      final b = _m(p, 'product');
      final photos = p['photos'] is List && (p['photos'] as List).isNotEmpty ? (p['photos'] as List).first as Map : {};
      return (
        title: _s(b['name']),
        sub: [_s(b['location']), stripTags(_s(b['text']))].where((e) => e.isNotEmpty).join(' · '),
        image: _img(photos['source']),
        chip: _s(b['price_formatted'])
      );
    case 'job':
      final b = _m(p, 'job');
      return (
        title: _s(b['title']),
        sub: [_s(b['location']), _s(b['type_meta'])].where((e) => e.isNotEmpty).join(' · '),
        image: _img(b['cover_image']),
        chip: _s(b['salary_minimum']).isEmpty ? null : '${_s(b['salary_minimum'])}-${_s(b['salary_maximum'])} ${_s(b['salary_minimum_currency'] is Map ? (b['salary_minimum_currency'] as Map)['code'] : '')}/${_s(b['pay_salary_per_meta'])}'
      );
    case 'course':
      final b = _m(p, 'course');
      return (
        title: _s(b['title']),
        sub: [_s(b['location']), '${_s(b['candidates_count'])} ${tr('candidates')}'].where((e) => e.isNotEmpty).join(' · '),
        image: _img(b['cover_image']),
        chip: _s(b['fees']).isEmpty ? null : _s(b['fees'])
      );
    case 'funding':
      final b = _m(p, 'funding');
      return (
        title: _s(b['title']),
        sub: '${_s(b['raised_amount'])} / ${_s(b['amount'])}',
        image: _img(b['cover_image']),
        chip: '${_s(b['funding_completion'])}%'
      );
    case 'offer':
      final b = _m(p, 'offer');
      return (title: _s(b['meta_title'] ?? b['title']), sub: stripTags(_s(b['description'])), image: null, chip: null);
    default:
      final b = _m(p, 'poll');
      return (title: stripTags(_s(p['text_plain'] ?? p['text'])), sub: '${(b['votes'] ?? '')}', image: null, chip: null);
  }
}

String? _img(dynamic v) {
  final s = v?.toString() ?? '';
  return s.isEmpty ? null : s;
}

Widget _card(BuildContext context, String filter, Map p) {
  final s = _summary(filter, p);
  return Card(
    clipBehavior: Clip.antiAlias,
    margin: const EdgeInsets.only(bottom: 12),
    child: InkWell(
      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => _ExploreDetail(filter: filter, post: p))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (s.image != null)
          AspectRatio(aspectRatio: 16 / 9, child: CachedNetworkImage(imageUrl: s.image!, fit: BoxFit.cover, errorWidget: (_, __, ___) => const SizedBox())),
        Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (s.chip != null && s.chip!.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Chip(label: Text(s.chip!), visualDensity: VisualDensity.compact),
              ),
            Text(s.title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            if (s.sub.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(s.sub, maxLines: 2, overflow: TextOverflow.ellipsis)),
            const SizedBox(height: 4),
            Text(_s(p['author_name'] ?? p['post_author_name']), style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 12)),
          ]),
        ),
      ]),
    ),
  );
}

class _ExploreDetail extends StatefulWidget {
  final String filter;
  final Map post;
  const _ExploreDetail({required this.filter, required this.post});

  @override
  State<_ExploreDetail> createState() => _ExploreDetailState();
}

class _ExploreDetailState extends State<_ExploreDetail> {
  String get filter => widget.filter;
  Map get post => widget.post;
  bool _voting = false;

  /// Adds, removes or changes the viewer's vote, then updates the local poll
  /// numbers only after the server answered 200.
  Future<void> _vote(Map option) async {
    if (_voting) return;
    final opts = (post['poll'] as Map)['options'] as List;
    final current = opts.cast<Map>().where((o) => isTrue(o['checked'])).toList();
    final id = option['option_id'].toString();
    final Map<String, dynamic> body;
    if (current.isEmpty) {
      body = {'do': 'vote', 'option_id': id};
    } else if (current.first['option_id'].toString() == id) {
      body = {'do': 'unvote', 'option_id': id};
    } else {
      body = {'do': 'change', 'option_id': id, 'checked_id': current.first['option_id'].toString()};
    }
    setState(() => _voting = true);
    var ok = false;
    try {
      ok = (await sendAPIRequest('feed/poll/vote', method: 'POST', body: body))['statusCode'] == 200;
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _voting = false;
      if (ok) {
        int v(Map o) => int.tryParse('${o['votes']}') ?? 0;
        if (current.isNotEmpty) {
          current.first['checked'] = false;
          current.first['votes'] = v(current.first) - 1;
        }
        if (body['do'] != 'unvote') {
          option['checked'] = true;
          option['votes'] = v(option) + 1;
        }
      }
    });
    if (!ok) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(tr('Could not complete the action'))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = _summary(filter, post);
    final key = {'article': 'blog'}[filter] ?? filter;
    final d = _m(post, key);
    final lines = <Widget>[];
    String body = '';
    if (filter == 'article') body = stripTags(_s(d['text']));
    if (filter == 'product' || filter == 'job' || filter == 'course' || filter == 'funding') {
      body = stripTags(_s(d['text'] ?? d['description']));
    }
    if (filter == 'offer') body = stripTags(_s(d['description']));
    if (filter == 'poll' && d['options'] is List) {
      final opts = d['options'] as List;
      final total = opts.fold<int>(0, (a, o) => a + (int.tryParse('${(o as Map)['votes']}') ?? 0));
      for (final o in opts) {
        final v = int.tryParse('${(o as Map)['votes']}') ?? 0;
        final mine = isTrue(o['checked']);
        lines.add(InkWell(
          key: ValueKey('pv-${o['option_id']}'),
          onTap: _voting ? null : () => _vote(o),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Icon(mine ? Icons.check_circle : Icons.radio_button_unchecked, size: 20),
                const SizedBox(width: 8),
                Expanded(child: Text(_s(o['text']))),
                Text(total == 0 ? '0%' : '${(v * 100 / total).round()}%'),
              ]),
              const SizedBox(height: 4),
              LinearProgressIndicator(value: total == 0 ? 0 : v / total, minHeight: 8),
            ]),
          ),
        ));
      }
    }
    return Scaffold(
      appBar: AppBar(title: Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis)),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        if (s.image != null)
          ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: CachedNetworkImage(
                  imageUrl: s.image!,
                  fit: BoxFit.cover,
                  errorWidget: (_, __, ___) => siteImageFallback())),
        const SizedBox(height: 12),
        if (s.chip != null && s.chip!.isNotEmpty) Wrap(children: [Chip(label: Text(s.chip!))]),
        Text(s.title, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
        const SizedBox(height: 6),
        Text(_s(post['author_name']), style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
        const SizedBox(height: 12),
        if (filter != 'article' && s.sub.isNotEmpty && filter != 'poll') Text(s.sub),
        if (body.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: SelectableText(body, style: const TextStyle(fontSize: 16, height: 1.5))),
        ...lines,
        if (filter == 'job' || filter == 'course')
          Padding(
            padding: const EdgeInsets.only(top: 20),
            child: FilledButton(
              key: const ValueKey('open-apply'),
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ApplyScreen(job: filter == 'job', post: post))),
              child: Text(tr('Apply')),
            ),
          ),
        if (filter != 'article' && filter != 'poll')
          Padding(
            padding: const EdgeInsets.only(top: 20),
            child: Text(tr(filter == 'job' || filter == 'course' ? 'Open the website to buy, donate or claim.' : 'Open the website to apply, buy, donate or claim.'), style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
          ),
      ]),
    );
  }
}


final walletProvider = FutureProvider.autoDispose<Map<String, dynamic>>((ref) async {
  final r = await sendAPIRequest('feed/wallet');
  if (r['statusCode'] != 200) throw 'error';
  final d = Map<String, dynamic>.from(r['body']['data'] as Map);
  setWalletCaps(d['capabilities']);
  return d;
});

/// The wallet's own numbers (balances, points value, withdraw limits) from GET wallet/summary.
final walletSummaryProvider = FutureProvider.autoDispose<WalletSummary>((ref) async {
  final r = await sendAPIRequest('wallet/summary');
  if (r['statusCode'] != 200) throw 'error';
  return WalletSummary.from(r);
});

/// The wallet's requests, newest first, from GET wallet/payments. It carries each request's
/// type, which the old history rows did not.
final walletPaymentsProvider = FutureProvider.autoDispose.family<List<Map>, String>((ref, type) async {
  final r = await sendAPIRequest('wallet/payments', queryParameters: {'type': type});
  if (r['statusCode'] != 200) throw 'error';
  final body = r['body'] is Map ? Map<String, dynamic>.from(r['body'] as Map) : <String, dynamic>{};
  final data = body['data'];
  return data is List ? data.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList() : <Map>[];
});

/// Known wallet/points entry kinds get a label; anything else is shown as the site sends it.
String _walletKind(String k) {
  const known = {'tip': 'Tip', 'recharge': 'Recharge', 'post': 'Post', 'comment': 'Comment', 'reaction': 'Reaction', 'withdraw': 'Withdraw', 'transfer': 'Transfer', 'user': 'Transfer', 'package': 'Package', 'chat': 'Chat payment', 'call': 'Call payment'};
  return known.containsKey(k) ? tr(known[k]!) : (k.isEmpty ? tr('Transaction') : k);
}

/// Wallet balance, points and recent history, plus send money and moving
/// earnings into the wallet (see wallet_actions.dart).
class WalletTab extends ConsumerWidget {
  const WalletTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(walletProvider);
    final money = ref.watch(moneyStatusProvider).value ?? const MoneyStatus();
    return RefreshIndicator(
      onRefresh: () async => ref.refresh(walletProvider.future),
      child: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, __) => ListView(children: [
          const SizedBox(height: 120),
          Center(child: Text(tr('Could not load'))),
          Center(child: TextButton(onPressed: () => ref.invalidate(walletProvider), child: Text(tr('Retry')))),
        ]),
        data: (d) {
          final tx = (d['transactions'] as List?) ?? const [];
          final summary = ref.watch(walletSummaryProvider);
          final payRows = ref.watch(walletPaymentsProvider('wallet')).value ?? const <Map>[];
                    return ListView(padding: const EdgeInsets.all(16), children: [
            if (isTrue(d['wallet_enabled'])) ...[
              /* balances and the points value come from wallet/summary; if that read fails the
                 site's own balance line still stands, so the screen never shows a blank wallet */
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    for (final line in (summary.value?.balances ?? const <WalletLine>[]))
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                          Flexible(child: Text(tr(line.label))),
                          Text(moneyIsolated(line.value), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                        ]),
                      ),
                    if ((summary.value?.balances ?? const []).isEmpty)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(tr('Wallet balance')),
                        trailing: Text(_s(d['balance_formatted']), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                      ),
                    if ((summary.value?.points ?? '').isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                          Flexible(child: Text(tr('Points'))),
                          Text(
                              '${summary.value!.points}'
                              '${(summary.value!.pointsValue).isEmpty ? '' : ' · ${tr('Worth')} ${summary.value!.pointsValue} ${summary.value!.currency}'}',
                              style: const TextStyle(fontWeight: FontWeight.w700),
                              textDirection: ui.TextDirection.ltr),
                        ]),
                      ),
                  ]),
                ),
              ),
              const SizedBox(height: 8),
              WalletOverview(data: d, onChanged: () => ref.invalidate(walletProvider)),
              const SizedBox(height: 8),
              WalletActions(data: d, onChanged: () => ref.invalidate(walletProvider), transfersAppEnabled: money.transfers),
              /* it says the top-up and paying rows are not in the app yet: it goes right under
                 them, where somebody looking for those buttons reads it, not after the history */
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(4, 8, 4, 0),
                child: Text(tr('Top-up and paying with the wallet are not available in the app yet.'),
                    key: const ValueKey('wallet_app_note'),
                    style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 12.5)),
              ),
              const SizedBox(height: 8),
              /* the new list carries each request's type, so it replaces the old rows; the old
                 rows are kept only as the fallback when the payments read brings nothing */
              for (final p in payRows)
                ListTile(
                  key: ValueKey('wallet_payment_${_s(p['id'] ?? p['payment_id'])}'),
                  title: Text(_walletKind(_s(p['type'] ?? p['payment_type'])),
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                  subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    if (_s(p['status']).isNotEmpty)
                      Text(walletPaymentStatusText(p['status']), style: const TextStyle(fontSize: 13)),
                    Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: Text(walletLocalTime(_s(p['date'] ?? p['insert_time'])),
                            style: const TextStyle(fontSize: 13), textDirection: ui.TextDirection.ltr)),
                  ]),
                  trailing: Text(
                      moneyIsolated(_s(p['amount_formatted']).isEmpty
                          ? _s(p['amount'])
                          : _s(p['amount_formatted']))),
                ),
              if (payRows.isEmpty)
              for (final t in tx.cast<Map>())
                ListTile(
                  title: Text(_s(t['node_type']).isEmpty ? _s(t['package_name']) : _walletKind(_s(t['node_type'])), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                  subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    // counterparty comes from the row's own node_id (user/tip/chat/call); direction from its own type
                    if (_s(t['user_fullname']).isNotEmpty) Text('${_s(t['type']) == 'out' ? tr('To') : tr('From')}: ${_s(t['user_fullname'])}', style: const TextStyle(fontSize: 14)),
                    Align(alignment: AlignmentDirectional.centerStart, child: Text(walletLocalTime(_s(t['date'])), style: const TextStyle(fontSize: 13), textDirection: ui.TextDirection.ltr)),
                  ]),
                  /* the history rows arrive without a currency: the amount carries the site's
                     own symbol, the same one the balance above prints */
                  trailing: Text(moneySigned(
                      _s(t['amount_formatted']).isEmpty
                          ? _s(t['amount'])
                          : _s(t['amount_formatted']),
                      outgoing: _s(t['type']) == 'out')),
                ),
            ],
            if (!isTrue(d['wallet_enabled'])) Center(child: Text(tr('Nothing here yet'))),
          ]);
        },
      ),
    );
  }
}

/// Wallet history times come from the server in UTC ("yyyy-MM-dd HH:mm:ss").
/// Show them in the device's local time with the offset spelled out.
String walletLocalTime(String raw, {Duration? offsetOverride}) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})[ T](\d{2}):(\d{2}):(\d{2})').firstMatch(raw.trim());
  if (m == null) return raw;
  final utc = DateTime.utc(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!), int.parse(m[4]!), int.parse(m[5]!), int.parse(m[6]!));
  final off = offsetOverride ?? utc.toLocal().timeZoneOffset;
  final l = utc.add(off);
  String two(int v) => v.toString().padLeft(2, '0');
  final sign = off.isNegative ? '-' : '+';
  final a = off.abs();
  return '${l.year}-${two(l.month)}-${two(l.day)} ${two(l.hour)}:${two(l.minute)}:${two(l.second)} UTC$sign${two(a.inHours)}:${two(a.inMinutes % 60)}';
}

