import 'dart:convert';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../utilities/functions.dart';
import '../../utilities/speaking_identity.dart';
import '../../widgets/acting_page_bar.dart';
import '../../widgets/post_engagement.dart' show decodeHtml;
import 'blog_write_screen.dart';

/// The site's blogs, as the app's own screen: the list, and writing an article from it.
///
/// GET feed/blogs answers the rows; the acting page (the `X-Acting-Page` header every request now
/// carries) decides whose they are, so the screen draws what the site sent and adds nothing of its
/// own. Writing goes through feed/blog/publish, which runs the website's own post_blog() rules; the
/// compose button appears only when the site says this identity may write free articles
/// (`can_write_blogs` and no `paid_blogs_enabled`, because a paid blog would charge the wallet).
///
/// Test seam: the two reads. Both answer like sendAPIRequest.
Future<Map<String, dynamic>> Function() blogsListApi =
    () => sendAPIRequest('feed/blogs');
Future<Map<String, dynamic>> Function() blogModulesApi =
    () => sendAPIRequest('feed/modules');

String _s(dynamic v) => v == null ? '' : '$v'.trim();

/// One article row, read defensively: the site names the same thing in more than one place.
class BlogRow {
  final String id, title, text, author, picture, time;
  const BlogRow({
    required this.id,
    required this.title,
    required this.text,
    required this.author,
    required this.picture,
    required this.time,
  });

  static String plain(String html) {
    if (html.isEmpty) return '';
    var t = html.replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n');
    t = t.replaceAll(RegExp(r'</(p|div|h[1-6]|li)\s*>', caseSensitive: false), '\n');
    t = t.replaceAll(RegExp(r'<[^>]+>'), '');
    return decodeHtml(t).replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
  }

  /// The article's own block. The site nests the article under `blog` (sometimes as a JSON string)
  /// and leaves `text_plain`/`time` beside it, so both are read: nothing is assumed to be absent.
  static Map<String, dynamic> blogOf(Map r) {
    final b = r['blog'];
    if (b is Map) return Map<String, dynamic>.from(b);
    if (b is String && b.trim().startsWith('{')) {
      try {
        final d = jsonDecode(b);
        if (d is Map) return Map<String, dynamic>.from(d);
      } catch (_) {/* an unreadable block is no block */}
    }
    return const <String, dynamic>{};
  }

  static List<BlogRow> list(dynamic body) {
    final d = body is Map ? body['data'] : null;
    final rows = d is List ? d : (d is Map && d['data'] is List ? d['data'] as List : const []);
    return [
      for (final r in rows.whereType<Map>())
        BlogRow(
          id: _s(r['post_id']),
          title: _s(r['post_title'] ?? r['title'] ?? r['text_title'] ?? blogOf(r)['title']),
          text: plain(_s(r['text_plain'] ??
              r['text_snippet'] ??
              r['post_text'] ??
              r['text'] ??
              blogOf(r)['text'])),
          author: _s(r['page_name'] ?? r['page_title'] ?? r['user_name'] ?? r['author_name']),
          picture: _s(r['page_picture'] ?? r['author_picture'] ?? r['user_picture']),
          time: _s(r['time_text'] ?? r['created_at'] ?? r['post_time'] ?? r['time']),
        ),
    ];
  }
}

class BlogsScreen extends ConsumerStatefulWidget {
  const BlogsScreen({super.key});

  @override
  ConsumerState<BlogsScreen> createState() => _BlogsScreenState();
}

class _BlogsScreenState extends ConsumerState<BlogsScreen> {
  List<BlogRow> _rows = const [];
  List<Map> _cats = const [];
  bool _canWrite = false;
  bool _loading = true;
  String _error = '';

  @override
  void initState() {
    super.initState();
    _load();
    _rights();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = '';
    });
    try {
      final r = await blogsListApi();
      if (!mounted) return;
      if (r['statusCode'] != 200) {
        setState(() {
          _loading = false;
          _error = refusalText(r);
        });
        return;
      }
      setState(() {
        _rows = BlogRow.list(r['body']);
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = tr('Could not load');
      });
    }
  }

  Future<void> _rights() async {
    try {
      final r = await blogModulesApi();
      if (!mounted || r['statusCode'] != 200) return;
      final d = r['body'] is Map ? (r['body'] as Map)['data'] : null;
      if (d is! Map) return;
      final free = d['blogs_enabled'] == 1 && d['can_write_blogs'] == 1 && d['paid_blogs_enabled'] != 1;
      final cats = [for (final x in (d['blog_categories'] as List? ?? [])) Map.from(x as Map)];
      setState(() {
        _canWrite = free;
        _cats = cats;
      });
    } catch (_) {/* no rights read: no compose button, and nothing claimed */}
  }

  Future<void> _compose() async {
    final ok = await Navigator.of(context).push<bool>(
        MaterialPageRoute(builder: (_) => BlogWriteScreen(categories: _cats)));
    if (ok == true) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final who = ref.watch(speakingIdentityProvider);
    return Scaffold(
      appBar: AppBar(
        /* the site has no public blog discovery route: this is the person's own articles, or the
           acting page's, and the title says which */
        title: Text(who.isPage ? tr('Page blogs') : tr('My blogs')),
        actions: [
          if (_canWrite)
            TextButton(
              key: const ValueKey('blogs_compose'),
              onPressed: _compose,
              child: Text(tr('Write')),
            ),
        ],
      ),
      body: Column(children: [
        const ActingPageBar(),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error.isNotEmpty
                  ? Center(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Text(_error, textAlign: TextAlign.center),
                      TextButton(
                          key: const ValueKey('blogs_retry'),
                          onPressed: _load,
                          child: Text(tr('Retry'))),
                    ]))
                  : _rows.isEmpty
                      ? Center(
                          child: Text(who.isPage
                              ? tr('No articles from this page yet')
                              : tr('No articles yet')))
                      : RefreshIndicator(
                          onRefresh: _load,
                          child: ListView.separated(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            itemCount: _rows.length,
                            separatorBuilder: (_, __) => const Divider(height: 1),
                            itemBuilder: (_, i) {
                              final b = _rows[i];
                              return ListTile(
                                key: ValueKey('blog_${b.id}'),
                                leading: CircleAvatar(
                                  backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest,
                                  backgroundImage: b.picture.isEmpty ? null : NetworkImage(b.picture),
                                  child: b.picture.isEmpty
                                      ? Text(b.author.isEmpty ? '?' : b.author.substring(0, 1))
                                      : null,
                                ),
                                title: Text(b.title.isEmpty ? tr('Untitled article') : b.title,
                                    maxLines: 2, overflow: TextOverflow.ellipsis),
                                subtitle: Text(
                                  [if (b.author.isNotEmpty) b.author, if (b.time.isNotEmpty) b.time]
                                      .join(' · '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              );
                            },
                          ),
                        ),
        ),
      ]),
    );
  }
}
