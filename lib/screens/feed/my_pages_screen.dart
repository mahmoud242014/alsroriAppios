import 'package:cached_network_image/cached_network_image.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../utilities/ar_count.dart';
import '../../utilities/functions.dart';
import '../../utilities/page_unread.dart';
import 'space_create_screen.dart';
import 'space_screen.dart';

/// The person's own pages, the way the site's account switcher lists them.
///
/// `feed/pages?view=manage` answers with the pages this account administers, so the list is the
/// account's own pages and not the public directory: the directory stays in [DirectoryScreen].
/// A page row opens the page itself; nothing here invents a follower count the server did not send.

/// The list of pages this account manages. Replaceable in tests, like every other list seam.
Future<Map<String, dynamic>> Function(String path, {Map<String, String>? queryParameters})
    myPagesRequest = (path, {Map<String, String>? queryParameters}) =>
        sendAPIRequest(path, queryParameters: queryParameters);

class MyPagesScreen extends StatefulWidget {
  const MyPagesScreen({super.key});

  @override
  State<MyPagesScreen> createState() => _MyPagesScreenState();
}

class _MyPagesScreenState extends State<MyPagesScreen> {
  List<Map<String, dynamic>>? _pages;
  bool _failed = false;

  /// Unread notifications per page, keyed by page id. Empty means the site sent none.
  Map<String, PageUnread> _unread = const {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await myPagesRequest('feed/pages', queryParameters: {'view': 'manage'});
      final data = (r['body'] is Map) ? (r['body']['data']) : null;
      final rows = (data is List)
          ? data.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
          : <Map<String, dynamic>>[];
      /* the counters are read with the list: a page with unread notifications says so on its row */
      final unread = await loadPageUnread();
      if (!mounted) return;
      setState(() {
        _pages = rows;
        _unread = {for (final p in unread.pages) p.pageId: p};
        _failed = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _pages = const [];
        _failed = true;
      });
    }
  }

  String _s(dynamic v) => v == null ? '' : '$v';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pages = _pages;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Pages')),
        actions: [
          IconButton(
            key: const Key('my_pages_create'),
            tooltip: tr('Create'),
            icon: const Icon(Icons.add),
            onPressed: () async {
              await Navigator.of(context)
                  .push(MaterialPageRoute(builder: (_) => const SpaceCreateScreen(type: 'pages')));
              if (mounted) _load();
            },
          ),
        ],
      ),
      body: pages == null
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: pages.isEmpty
                  ? ListView(children: [
                      const SizedBox(height: 80),
                      Icon(Icons.flag_outlined,
                          size: 44, color: theme.colorScheme.onSurfaceVariant),
                      const SizedBox(height: 12),
                      Center(
                        child: Text(_failed ? tr('Could not load your pages') : tr('You have no pages yet'),
                            key: const Key('my_pages_empty'),
                            style: theme.textTheme.bodyMedium),
                      ),
                    ])
                  : ListView.separated(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      itemCount: pages.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 2),
                      itemBuilder: (context, i) {
                        final p = pages[i];
                        final name = _s(p['page_name']).isNotEmpty
                            ? _s(p['page_name'])
                            : _s(p['page_title']);
                        final category = _s(p['category_name']).isNotEmpty
                            ? _s(p['category_name'])
                            : _s(p['page_category']);
                        final likes = int.tryParse(_s(p['likes'])) ?? 0;
                        final picture = _s(p['page_picture']);
                        return ListTile(
                          key: ValueKey('my_page_row_${_s(p['page_id'])}'),
                          leading: Stack(clipBehavior: Clip.none, children: [
                            CircleAvatar(
                              radius: 22,
                              backgroundColor: theme.colorScheme.surfaceContainerHighest,
                              backgroundImage:
                                  picture.isEmpty ? null : CachedNetworkImageProvider(picture),
                              child: picture.isEmpty ? const Icon(Icons.flag_outlined) : null,
                            ),
                            /* the count sits on the page's picture: the site's own list puts it there,
                               and a badge floating beside the chevron reads as a row action */
                            if ((_unread[_s(p['page_id'])]?.unread ?? 0) > 0)
                              PositionedDirectional(
                                end: -4,
                                bottom: -2,
                                child: Container(
                                  key: ValueKey('my_page_unread_${_s(p['page_id'])}'),
                                  constraints: const BoxConstraints(minWidth: 18),
                                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                  decoration: BoxDecoration(
                                      color: theme.colorScheme.error,
                                      borderRadius: BorderRadius.circular(9),
                                      border: Border.all(color: theme.colorScheme.surface, width: 1.5)),
                                  child: Text(
                                      '${_unread[_s(p['page_id'])]!.unread}',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: theme.colorScheme.onError)),
                                ),
                              ),
                          ]),
                          title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
                          subtitle: Text(
                            [
                              if (category.isNotEmpty) category,
                              if (likes > 0)
                                arCount(likes,
                                    arabic: true,
                                    one: tr('like one'),
                                    two: tr('like two'),
                                    few: tr('like few'),
                                    many: tr('like many'),
                                    plural: tr('like one')),
                            ].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => Navigator.of(context).push(MaterialPageRoute(
                              builder: (_) => SpaceScreen(type: 'page', id: _s(p['page_id'])))),
                        );
                      },
                    ),
            ),
    );
  }
}
