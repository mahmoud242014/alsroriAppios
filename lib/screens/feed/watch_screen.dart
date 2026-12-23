import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../utilities/functions.dart' show sendAPIRequest, decodeHtmlEntities;
import '../../widgets/tab_navigator.dart' show mediaRoute;
import '../../widgets/watch_card.dart';
import 'videos_screen.dart' as player;

/// The site's Watch page: one call, `GET feed/watch`, and the server decides the order.
///
/// `posts` arrives discover-first and then the people this account follows — the app never sorts or
/// merges; it draws what came back. A category is a chip: picking one asks the route again with
/// `category_id`, and the site answers with that category's own set (its children and siblings, by
/// its own rule). `offset` pages with `has_more`.
///
/// Test seam: replaces the read.
Future<Map<String, dynamic>> Function(Map<String, String> query) watchRequest =
    (query) async => Map<String, dynamic>.from(
        await sendAPIRequest('feed/watch', queryParameters: query));

String _s(dynamic v) => v == null ? '' : decodeHtmlEntities(v.toString());

class WatchCategory {
  final String id;
  final String name;
  const WatchCategory({required this.id, required this.name});

  static WatchCategory? from(dynamic row) {
    if (row is! Map) return null;
    final id = _s(row['category_id']).trim();
    if (id.isEmpty) return null;
    return WatchCategory(id: id, name: _s(row['category_name']).trim());
  }
}

class WatchScreen extends StatefulWidget {
  const WatchScreen({super.key});

  @override
  State<WatchScreen> createState() => _WatchScreenState();
}

class _WatchScreenState extends State<WatchScreen> {
  List<WatchCategory> _categories = const [];
  List<Map<String, dynamic>> _posts = const [];
  String _categoryId = '';
  bool _loading = true, _more = false, _hasMore = false;
  String _code = '';
  int _offset = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool append = false}) async {
    setState(() {
      if (append) {
        _more = true;
      } else {
        _loading = true;
        _offset = 0;
        _code = '';
      }
    });
    try {
      final answer = await watchRequest({
        if (_categoryId.isNotEmpty) 'category_id': _categoryId,
        if (append) 'offset': '$_offset',
      });
      final body = answer['body'] is Map ? answer['body'] as Map : const {};
      final data = body['data'] is Map ? body['data'] as Map : const {};
      final status = answer['statusCode'];
      if (status != 200) {
        final said = _s(body['message'] ?? body['error']);
        final code = said.contains('||') ? said.split('||').last.trim() : '';
        if (!mounted) return;
        setState(() {
          _loading = false;
          _more = false;
          _code = code.isNotEmpty ? code : 'REQUEST_FAILED';
          if (code == 'CATEGORY_NOT_FOUND') _categoryId = '';
        });
        return;
      }
      final cats = [for (final row in (data['categories'] as List? ?? const [])) WatchCategory.from(row)]
          .whereType<WatchCategory>()
          .toList();
      final rows = [
        for (final row in (data['posts'] as List? ?? const []))
          if (row is Map) Map<String, dynamic>.from(row)
      ];
      if (!mounted) return;
      setState(() {
        if (cats.isNotEmpty) _categories = cats;
        _posts = append ? [..._posts, ...rows] : rows;
        _hasMore = body['has_more'] == true;
        _offset = append ? _offset + rows.length : rows.length;
        _loading = false;
        _more = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _more = false;
        _code = 'REQUEST_FAILED';
      });
    }
  }

  void _pick(String id) {
    setState(() => _categoryId = id);
    _load();
  }

  String _errorText() {
    switch (_code) {
      case 'WATCH_DISABLED':
        return tr('Watch is closed right now.');
      case 'CATEGORY_NOT_FOUND':
        return tr('This category is no longer there.');
      default:
        return tr('Could not load. Try again later.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('Watch'))),
      body: RefreshIndicator(
        onRefresh: () => _load(),
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(children: [
                if (_categories.isNotEmpty)
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    child: Row(children: [
                      Padding(
                        padding: const EdgeInsetsDirectional.only(end: 8),
                        child: ChoiceChip(
                          key: const ValueKey('watch_cat_all'),
                          label: Text(tr('All')),
                          selected: _categoryId.isEmpty,
                          onSelected: (_) => _pick(''),
                        ),
                      ),
                      for (final c in _categories)
                        Padding(
                          padding: const EdgeInsetsDirectional.only(end: 8),
                          child: ChoiceChip(
                            key: ValueKey('watch_cat_${c.id}'),
                            label: Text(c.name),
                            selected: _categoryId == c.id,
                            onSelected: (_) => _pick(c.id),
                          ),
                        ),
                    ]),
                  ),
                if (_code.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(children: [
                      Text(_errorText(), key: const ValueKey('watch_error'), textAlign: TextAlign.center),
                      TextButton(
                        key: const ValueKey('watch_retry'),
                        onPressed: () => _load(),
                        child: Text(tr('Retry')),
                      ),
                    ]),
                  )
                else if (_posts.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(tr('Nothing to watch yet.'),
                        key: const ValueKey('watch_empty'), textAlign: TextAlign.center),
                  )
                else
                  for (final post in _posts)
                    WatchCard(
                      key: ValueKey('watch_post-${_s(post['post_id'])}'),
                      post: post,
                      onTap: () => Navigator.of(context)
                          .push(mediaRoute((_) => player.WatchScreen(post: post))),
                    ),
                if (_hasMore)
                  Center(
                    child: _more
                        ? const Padding(padding: EdgeInsets.all(12), child: CircularProgressIndicator())
                        : TextButton(
                            key: const ValueKey('watch_more'),
                            onPressed: () => _load(append: true),
                            child: Text(tr('Show more')),
                          ),
                  ),
              ]),
      ),
    );
  }
}
