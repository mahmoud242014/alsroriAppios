import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../utilities/functions.dart';
import 'post_detail_screen.dart';
import 'profile_screen.dart';
import 'space_screen.dart';
import '../../widgets/post_engagement.dart' show decodeHtml;
import 'explore_screen.dart' show stripTags;
import '../../widgets/family_badge.dart';
import '../../utilities/ar_count.dart';
import '../../widgets/empty_state.dart';

/// Site-wide search over GET /feed/search (read-only). Tabs follow the server's own `tab` switch in
/// the search trait: users, posts, pages, groups, events, blogs, plus hashtags (contract C:
/// feed/search?tab=hashtags -> data[{hashtag, frequency}]; tapping a tag searches posts for #tag).
/// With an empty query the hashtags tab shows GET feed/hashtags/trending; a 404/403 hides it.
/// Posts and blogs open through the existing PostDetailScreen by post_id (the site applies its privacy check).
/// The route returns no has_more, so a page counts as the last one when it comes back empty.
/// Seam for tests; the default calls the site.
Future<Map<String, dynamic>> Function(String q, String tab, int offset) siteSearchRequest =
    (q, tab, offset) async => Map<String, dynamic>.from(
        await sendAPIRequest('feed/search', queryParameters: {'q': q, 'tab': tab, 'offset': '$offset'}));

/// GET feed/hashtags/trending -> data[{hashtag, frequency}]; 404/403 means the site has no trending.
Future<Map<String, dynamic>> Function() trendingHashtagsRequest =
    () async => Map<String, dynamic>.from(await sendAPIRequest('feed/hashtags/trending'));

Duration siteSearchDebounce = const Duration(milliseconds: 400);
Duration siteSearchTimeout = const Duration(seconds: 15);

const _tabs = ['users', 'posts', 'pages', 'groups', 'events', 'blogs', 'hashtags'];

class _TabState {
  List<Map> items = [];
  int page = 0;
  bool done = false;
  bool loading = false;
  bool failed = false;
  bool loaded = false;
}

class SiteSearchScreen extends StatefulWidget {
  const SiteSearchScreen({super.key});

  @override
  State<SiteSearchScreen> createState() => _SiteSearchScreenState();
}

class _SiteSearchScreenState extends State<SiteSearchScreen> with SingleTickerProviderStateMixin {
  final _input = TextEditingController();
  late final TabController _tc = TabController(length: _tabs.length, vsync: this)..addListener(_onTab);
  final Map<String, _TabState> _st = {for (final t in _tabs) t: _TabState()};
  Timer? _debounce;
  String _query = '';
  int _gen = 0; /* bumps on every new query so an old answer cannot fill the new list */
  List<Map>? _trending; /* null: not asked yet for this query generation */
  bool _trendingFailed = false;
  bool _trendingHidden = false; /* 404/403: the site has no trending - show the plain hint instead */
  int _trendingGen = -1;

  @override
  void dispose() {
    _debounce?.cancel();
    _tc.dispose();
    _input.dispose();
    super.dispose();
  }

  void _onTab() {
    if (_tc.indexIsChanging) return;
    final t = _tabs[_tc.index];
    if (t == 'hashtags' && _query.isEmpty) {
      _ensureTrending();
    } else {
      _ensure(t);
    }
  }

  void _changed(String v) {
    _debounce?.cancel();
    _debounce = Timer(siteSearchDebounce, () {
      final q = v.trim();
      if (q == _query) return;
      setState(() {
        _query = q;
        _gen++;
        for (final t in _tabs) {
          _st[t] = _TabState();
        }
      });
      if (q.isNotEmpty) {
        _ensure(_tabs[_tc.index]);
      } else if (_tabs[_tc.index] == 'hashtags') {
        _ensureTrending();
      }
    });
  }

  void _ensureTrending() {
    if (_trendingGen == _gen && (_trending != null || _trendingFailed || _trendingHidden)) return;
    _loadTrending();
  }

  Future<void> _loadTrending() async {
    final gen = _gen;
    setState(() {
      _trending = null;
      _trendingFailed = false;
      _trendingHidden = false;
      _trendingGen = gen;
    });
    int? code;
    Map? body;
    try {
      final r = await trendingHashtagsRequest().timeout(siteSearchTimeout);
      code = r['statusCode'] is int ? r['statusCode'] as int : int.tryParse('${r['statusCode']}');
      body = r['body'] is Map ? r['body'] as Map : null;
    } catch (_) {}
    if (!mounted || gen != _gen) return;
    List<Map>? ok;
    if (code == 200 && body != null && body['status'] == 'success' && body['data'] is List) {
      ok = (body['data'] as List).whereType<Map>().where((m) => '${m['hashtag'] ?? ''}'.trim().isNotEmpty).toList();
    }
    setState(() {
      if (code == 404 || code == 403) {
        _trendingHidden = true;
      } else if (ok != null) {
        _trending = ok;
      } else {
        _trendingFailed = true;
      }
    });
  }

  /// Tapping a hashtag searches the posts tab for the #tag (contract C: feed/search?tab=posts&q=%23tag).
  void _openTag(String raw) {
    final tag = raw.trim().replaceFirst(RegExp(r'^#+'), '');
    if (tag.isEmpty) return;
    _input.text = '#$tag';
    _input.selection = TextSelection.collapsed(offset: _input.text.length);
    _tc.animateTo(_tabs.indexOf('posts'));
    _changed(_input.text);
  }

  void _ensure(String tab) {
    final s = _st[tab]!;
    if (_query.isEmpty || s.loaded || s.loading) return;
    _load(tab);
  }

  Future<void> _load(String tab) async {
    final s = _st[tab]!;
    if (s.loading || s.done || _query.isEmpty) return;
    final gen = _gen, q = _query, page = s.page;
    setState(() {
      s.loading = true;
      s.failed = false;
    });
    List<Map>? got;
    try {
      final r = await siteSearchRequest(q, tab, page).timeout(siteSearchTimeout);
      final b = r['body'];
      if (r['statusCode'] == 200 && b is Map && b['status'] == 'success' && b['data'] is List) {
        got = (b['data'] as List).whereType<Map>().toList();
      }
    } catch (_) {}
    if (!mounted || gen != _gen) return; /* the query changed meanwhile: drop this answer */
    setState(() {
      s.loading = false;
      s.loaded = true;
      if (got == null) {
        s.failed = true;
        return;
      }
      if (got.isEmpty) {
        s.done = true;
      } else {
        final seen = s.items.map((e) => _idOf(tab, e)).toSet();
        for (final e in got) {
          final id = _idOf(tab, e);
          if (id.isEmpty || !seen.add(id)) continue;
          s.items.add(e);
        }
        s.page = page + 1;
      }
    });
  }

  static const _idKey = {'users': 'user_id', 'posts': 'post_id', 'blogs': 'post_id', 'pages': 'page_id', 'groups': 'group_id', 'events': 'event_id', 'hashtags': 'hashtag'};

  /// The row's own id for its tab. Empty means the row is unusable and is not shown.
  String _idOf(String tab, Map i) => (i[_idKey[tab]] ?? '').toString().trim();

  String _title(String tab, Map i) {
    switch (tab) {
      case 'users':
        final n = '${i['user_firstname'] ?? ''} ${i['user_lastname'] ?? ''}'.trim();
        return n.isEmpty ? (i['user_name'] ?? '').toString() : n;
      case 'posts':
        return (i['post_author_name'] ?? '').toString();
      case 'blogs':
        return ((i['blog'] is Map ? (i['blog'] as Map)['title'] : null) ?? i['post_author_name'] ?? '').toString();
      case 'pages':
        return (i['page_title'] ?? i['page_name'] ?? '').toString();
      case 'groups':
        return (i['group_title'] ?? i['group_name'] ?? '').toString();
      case 'hashtags':
        return '\u2066#' + (i['hashtag'] ?? '').toString().trim().replaceFirst(RegExp(r'^#+'), '') + '\u2069'; /* isolate the #tag inside right-to-left text */
      default:
        return (i['event_title'] ?? '').toString();
    }
  }

  String _sub(String tab, Map i) {
    switch (tab) {
      case 'users':
        final u = (i['user_name'] ?? '').toString();
        return u.isEmpty ? '' : '\u2066@$u\u2069'; /* keep @name in order inside right-to-left text */
      case 'posts':
        return decodeHtml((i['text_plain'] ?? '').toString()).trim();
      case 'blogs':
        return stripTags(((i['blog'] is Map ? (i['blog'] as Map)['text'] : null) ?? '').toString()).trim();
      case 'pages':
        return '${i['page_likes'] ?? 0} ${tr('likes')}';
      case 'groups':
        return '${i['group_members'] ?? 0} ${tr('members')}';
      case 'hashtags':
        return '${i['frequency'] ?? 0} ${tr('posts')}';
      default:
        return [(i['event_start_date'] ?? '').toString(), (i['event_location'] ?? '').toString()].where((e) => e.isNotEmpty).join(' · ');
    }
  }

  String _pic(String tab, Map i) => (i['user_picture'] ?? i['post_author_picture'] ?? i['page_picture'] ?? i['group_picture'] ?? i['event_picture'] ?? '').toString();

  Widget _trendingBody() {
    if (_trendingHidden) {
      return const Center(key: Key('search_hint_hashtags'), child: Padding(padding: EdgeInsets.all(24), child: SizedBox.shrink()));
    }
    if (_trendingFailed) {
      return Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(tr('Could not load. Check your connection and try again.'), key: const Key('trending_error'), textAlign: TextAlign.center),
        const SizedBox(height: 8),
        OutlinedButton(key: const Key('trending_retry'), onPressed: _loadTrending, child: Text(tr('Retry'))),
      ]));
    }
    final t = _trending;
    if (t == null) return const _SearchLoading();
    if (t.isEmpty) return Center(child: Text(tr('No trending hashtags right now'), key: const Key('trending_empty')));
    return ListView.builder(
      key: const Key('trending_list'),
      itemCount: t.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) {
          return Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Text(tr('Trending hashtags'), key: const Key('trending_header'), style: Theme.of(context).textTheme.titleSmall));
        }
        final m = t[index - 1];
        final tag = (m['hashtag'] ?? '').toString().trim();
        return ListTile(
          key: Key('trending_item_$tag'),
          leading: const CircleAvatar(child: Icon(Icons.tag, size: 18)),
          title: Text('\u2066#' + tag.replaceFirst(RegExp(r'^#+'), '') + '\u2069', maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text("${m['frequency'] ?? 0} ${tr('posts')}", maxLines: 1),
          onTap: () => _openTag(tag),
        );
      },
    );
  }

  Widget _list(String tab) {
    final s = _st[tab]!;
    if (_query.isEmpty) {
      if (tab == 'hashtags') return _trendingBody();
      return Center(key: Key('search_hint_$tab'), child: Padding(padding: const EdgeInsets.all(24), child: Text(tr('Search people, pages, groups and events'), textAlign: TextAlign.center)));
    }
    if (s.items.isEmpty) {
      if (s.loading || !s.loaded && !s.failed) return const _SearchLoading();
      if (s.failed) {
        return Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(tr('Could not search. Check your connection and try again.'), key: Key('search_error_$tab'), textAlign: TextAlign.center),
          const SizedBox(height: 8),
          OutlinedButton(key: Key('search_retry_$tab'), onPressed: () => _load(tab), child: Text(tr('Retry'))),
        ]));
      }
      return EmptyState(
          key: Key('search_empty_$tab'),
          icon: Icons.search_off,
          title: tr('No results'));
    }
    return NotificationListener<ScrollEndNotification>(
        onNotification: (n) {
          if (n.metrics.extentAfter < 80 && n.metrics.maxScrollExtent > 0 && !s.loading && !s.failed && !s.done) _load(tab);
          return false;
        },
        child: ListView.builder(
      key: Key('search_list_$tab'),
      itemCount: s.items.length + 1,
      itemBuilder: (context, index) {
        if (index == s.items.length) {
          if (s.done) return const SizedBox(height: 24);
          if (s.failed) {
            return Padding(
                padding: const EdgeInsets.all(8),
                child: Center(child: OutlinedButton(key: Key('search_retry_$tab'), onPressed: () => _load(tab), child: Text(tr('Retry')))));
          }
          /* manual, and on reaching the end by scrolling: no chain of requests when a page is short */
          if (s.loading) return const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator()));
          return Padding(
              padding: const EdgeInsets.all(8),
              child: Center(child: TextButton(key: Key('search_more_$tab'), onPressed: () => _load(tab), child: Text(tr('Load more')))));
        }
        final i = s.items[index];
        final pic = _pic(tab, i);
        final title = _title(tab, i);
        final sub = _sub(tab, i);
        final uname = (i['user_name'] ?? '').toString();
        return ListTile(
          key: Key('search_item_${tab}_${_idOf(tab, i)}'),
          leading: CircleAvatar(backgroundImage: pic.isEmpty ? null : CachedNetworkImageProvider(pic, maxWidth: 192)),
          title: Row(children: [
            Flexible(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis)),
            if (tab == 'users' && (isTrue(i['user_verified']) || familyFlagOf(i)))
              Padding(
                  padding: const EdgeInsetsDirectional.only(start: 4),
                  child: VerifiedMarks(
                      verified: isTrue(i['user_verified']),
                      family: familyFlagOf(i),
                      size: 16,
                      color: const Color(0xFF1877F2))),
          ]),
          subtitle: sub.isEmpty ? null : Text(sub, maxLines: tab == 'posts' || tab == 'blogs' ? 2 : 1, overflow: TextOverflow.ellipsis),
          /* people open their profile, posts and blogs open the post screen, pages/groups/events open SpaceScreen (GET feed/space, the site applies its privacy rules); any of them only with a usable id */
          onTap: tab == 'hashtags'
              ? () => _openTag(_idOf(tab, i))
              : tab == 'users' && uname.isNotEmpty
              ? () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ProfileScreen(username: uname)))
              : (tab == 'posts' || tab == 'blogs') && RegExp(r'^[0-9]+$').hasMatch(_idOf(tab, i))
                  ? () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => PostDetailScreen(postId: _idOf(tab, i))))
                  : (tab == 'pages' || tab == 'groups' || tab == 'events') && isSpaceId(_idOf(tab, i))
                      ? () => Navigator.of(context).push(MaterialPageRoute(
                          builder: (_) => SpaceScreen(type: tab == 'pages' ? 'page' : tab == 'groups' ? 'group' : 'event', id: _idOf(tab, i))))
                      : null,
        );
      },
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          key: const Key('site_search_input'),
          controller: _input,
          autofocus: true,
          textInputAction: TextInputAction.search,
          onChanged: _changed,
          decoration: InputDecoration(hintText: tr('Search'), border: InputBorder.none),
        ),
        bottom: TabBar(controller: _tc, isScrollable: true, tabAlignment: TabAlignment.start, tabs: [Tab(text: tr('People')), Tab(text: tr('Posts')), Tab(text: tr('Pages')), Tab(text: tr('Groups')), Tab(text: tr('Events')), Tab(text: tr('Blogs')), Tab(text: tr('Hashtags'))]),
      ),
      body: TabBarView(controller: _tc, children: [for (final t in _tabs) _list(t)]),
    );
  }
}

class _SearchLoading extends StatelessWidget {
  const _SearchLoading();

  @override
  Widget build(BuildContext context) => Center(
    child: Column(mainAxisSize: MainAxisSize.min, children: [
      SizedBox.square(dimension: 40, child: CircularProgressIndicator(
        key: const Key('search_loading'), strokeWidth: 4,
        backgroundColor: Theme.of(context).colorScheme.primary.withValues(alpha: .24),
        semanticsLabel: tr('Loading'),
      )),
      const SizedBox(height: 12),
      Text(tr('Loading'), style: Theme.of(context).textTheme.labelLarge),
    ]),
  );
}
