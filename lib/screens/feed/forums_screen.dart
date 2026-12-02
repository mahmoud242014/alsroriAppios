import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../utilities/functions.dart';
import '../../widgets/post_engagement.dart';

String _s(dynamic v) => v == null ? '' : decodeHtml(v.toString());

/// Test hook: replaces the forums API call with an offline fixture.
Future<Map<String, dynamic>> Function(String endpoint, Map<String, dynamic>? query)? debugForumsApi;

/// Read-only forums: forum tree, a forum's threads and a thread's replies.
/// New thread and reply go through feed/forums/thread|reply (the site's own forum rules). Editing and deleting are NOT in the app.
class ForumsTab extends StatefulWidget {
  const ForumsTab({super.key});
  @override
  State<ForumsTab> createState() => _ForumsTabState();
}

class _ForumsTabState extends State<ForumsTab> {
  late Future<List<dynamic>> _f = _load();

  Future<List<dynamic>> _load() async {
    final r = await sendAPIRequest('feed/forums');
    if (r['statusCode'] != 200) throw 'error';
    return List<dynamic>.from(r['body']['data']['forums'] ?? []);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<dynamic>>(
      future: _f,
      builder: (c, s) {
        if (s.hasError) {
          return Center(child: TextButton(onPressed: () => setState(() => _f = _load()), child: Text(tr('Retry'))));
        }
        if (!s.hasData) return const Center(child: CircularProgressIndicator());
        final items = <Widget>[];
        void add(Map f, int depth) {
          items.add(ListTile(
            contentPadding: EdgeInsetsDirectional.only(start: 16.0 + depth * 20, end: 16),
            leading: const Icon(Icons.forum_outlined),
            title: Text(_s(f['forum_name'])),
            subtitle: Text('${_s(f['total_threads'])} ${tr('Threads')} · ${_s(f['total_replies'])} ${tr('Replies')}'),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ForumScreen(forumId: _s(f['forum_id']), title: _s(f['forum_name'])))),
          ));
          for (final ch in (f['childs'] as List?) ?? const []) {
            add(ch as Map, depth + 1);
          }
        }
        for (final f in s.data!) {
          add(f as Map, 0);
        }
        if (items.isEmpty) return Center(child: Text(tr('Nothing here yet')));
        return RefreshIndicator(onRefresh: () async => setState(() => _f = _load()), child: ListView(children: items));
      },
    );
  }
}

class _Paged extends StatefulWidget {
  final Map<String, String> query;
  final String listKey;
  final Widget Function(Map item) tile;
  final Widget Function(Map head)? headerBuilder;
  const _Paged({super.key, required this.query, required this.listKey, required this.tile, this.headerBuilder});
  @override
  State<_Paged> createState() => _PagedState();
}

class _PagedState extends State<_Paged> {
  final _items = <dynamic>[];
  Map? _head;
  bool _more = true, _busy = false, _err = false;
  int _off = 0;

  @override
  void initState() {
    super.initState();
    _next();
  }

  Future<void> _next() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _err = false;
    });
    try {
      final q = {...widget.query, 'offset': '$_off'};
      final r = debugForumsApi != null ? await debugForumsApi!('feed/forums', q) : await sendAPIRequest('feed/forums', queryParameters: q);
      if (r['statusCode'] != 200) throw 'error';
      final d = Map<String, dynamic>.from(r['body']['data'] as Map);
      _head = d;
      _items.addAll((d[widget.listKey] as List?) ?? const []);
      _off = (d['next_offset'] as num?)?.toInt() ?? _items.length;
      _more = d['has_more'] == true;
    } catch (_) {
      _err = true;
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    if (_head == null) {
      return Center(child: _err ? TextButton(onPressed: _next, child: Text(tr('Retry'))) : const CircularProgressIndicator());
    }
    return ListView(children: [
      if (widget.headerBuilder != null) widget.headerBuilder!(_head!),
      for (final i in _items) widget.tile(i as Map),
      if (_err) Center(child: TextButton(onPressed: _next, child: Text(tr('Retry')))),
      if (_more && !_err) Center(child: TextButton(onPressed: _busy ? null : _next, child: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : Text(tr('Load more')))),
      const SizedBox(height: 24),
    ]);
  }
}

/// Asks for text (and a title for a thread) and posts it through the site's own forum rules.
Future<bool> _compose(BuildContext context, {required bool thread, required String path, required Map<String, String> ids}) async {
  final title = TextEditingController();
  final text = TextEditingController();
  String? error;
  bool busy = false;
  final ok = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) => Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.of(ctx).viewInsets.bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (thread) TextField(key: const ValueKey('forum-title'), controller: title, maxLength: 255, decoration: InputDecoration(labelText: tr('Title'), border: const OutlineInputBorder())),
          const SizedBox(height: 8),
          TextField(key: const ValueKey('forum-text'), controller: text, minLines: 4, maxLines: 8, decoration: InputDecoration(labelText: tr(thread ? 'Text' : 'Your reply'), border: const OutlineInputBorder())),
          if (error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(error!, style: TextStyle(color: Theme.of(ctx).colorScheme.error))),
          const SizedBox(height: 8),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: FilledButton(
              key: const ValueKey('forum-send'),
              onPressed: busy
                  ? null
                  : () async {
                      setS(() {
                        busy = true;
                        error = null;
                      });
                      try {
                        final r = await sendAPIRequest(path, method: 'POST', body: {...ids, if (thread) 'title': title.text.trim(), 'text': text.text.trim()});
                        if (r['statusCode'] == 200) {
                          if (ctx.mounted) Navigator.of(ctx).pop(true);
                          return;
                        }
                        error = r['body']?['message']?.toString() ?? tr('Something went wrong!');
                      } catch (_) {
                        error = tr('Something went wrong!');
                      }
                      setS(() => busy = false);
                    },
              child: Text(tr('Post')),
            ),
          ),
        ]),
      ),
    ),
  );
  title.dispose();
  text.dispose();
  return ok == true;
}

class ForumScreen extends StatefulWidget {
  final String forumId, title;
  const ForumScreen({super.key, required this.forumId, required this.title});
  @override
  State<ForumScreen> createState() => _ForumScreenState();
}

class _ForumScreenState extends State<ForumScreen> {
  int _rev = 0;
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      floatingActionButton: FloatingActionButton.extended(
        key: const ValueKey('new-thread'),
        icon: const Icon(Icons.add),
        label: Text(tr('New thread')),
        onPressed: () async {
          if (await _compose(context, thread: true, path: 'feed/forums/thread', ids: {'forum_id': widget.forumId})) setState(() => _rev++);
        },
      ),
      body: _Paged(
        key: ValueKey('threads-$_rev'),
        query: {'forum_id': widget.forumId},
        listKey: 'threads',
        tile: (t) => ListTile(
          title: Text(_s(t['title']), maxLines: 2, overflow: TextOverflow.ellipsis),
          subtitle: Text('${_s(t['snippet'])}\n${_s(t['author_name'])} · ${_s(t['replies'])} ${tr('Replies')} · ${_s(t['views'])} ${tr('Views')}', maxLines: 3, overflow: TextOverflow.ellipsis),
          isThreeLine: true,
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ThreadScreen(threadId: _s(t['thread_id'])))),
        ),
      ),
    );
  }
}

class ThreadScreen extends StatefulWidget {
  final String threadId;
  const ThreadScreen({super.key, required this.threadId});
  @override
  State<ThreadScreen> createState() => _ThreadScreenState();
}

class _ThreadScreenState extends State<ThreadScreen> {
  int _rev = 0;
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('Thread'))),
      floatingActionButton: FloatingActionButton.extended(
        key: const ValueKey('new-reply'),
        icon: const Icon(Icons.reply),
        label: Text(tr('Reply')),
        onPressed: () async {
          if (await _compose(context, thread: false, path: 'feed/forums/reply', ids: {'thread_id': widget.threadId})) setState(() => _rev++);
        },
      ),
      body: _Paged(
        key: ValueKey('replies-$_rev'),
        query: {'thread_id': widget.threadId},
        listKey: 'replies',
        headerBuilder: (h) {
          final t = (h['thread'] as Map?) ?? const {};
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_s(t['title']), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              Text(_s(t['author_name']), style: const TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              Text(_s(t['text_plain'])),
              const Divider(height: 24),
            ]),
          );
        },
        tile: (r) => ListTile(
          leading: CircleAvatar(backgroundImage: _s(r['author_picture']).startsWith('http') ? NetworkImage(_s(r['author_picture'])) : null),
          title: Text(_s(r['author_name']), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
          subtitle: Text(_s(r['text_plain'])),
        ),
      ),
    );
  }
}
