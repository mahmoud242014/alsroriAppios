import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/user_provider.dart';
import '../../modals/report_modal.dart';
import '../../utilities/functions.dart';
import '../../widgets/post_engagement.dart';
import '../../widgets/empty_state.dart';

String _s(dynamic v) => v == null ? '' : decodeHtml(v.toString());

/// A timestamp, isolated so RTL does not reverse its dashes (`2026-12-19` came out `19-12-2026`).
String _ltr(String v) => v.trim().isEmpty ? '' : '\u2066$v\u2069';

/// Test hook: replaces the forums API call with an offline fixture.
Future<Map<String, dynamic>> Function(String endpoint, Map<String, dynamic>? query)? debugForumsApi;

/// Test seam: forum writes (contract F): thread/edit, thread/delete, reply/edit, reply/delete.
Future<Map<String, dynamic>> Function(String path, Map<String, dynamic> body) forumsWriter =
    (path, body) async => Map<String, dynamic>.from(await sendAPIRequest(path, method: 'POST', body: body));

Future<Map<String, dynamic>> _read(String endpoint, Map<String, dynamic>? query) async =>
    debugForumsApi != null ? await debugForumsApi!(endpoint, query) : await sendAPIRequest(endpoint, queryParameters: query);

/// The current user's id, for the own-item gate on edit/delete (contract F: author only, the
/// site enforces author-or-moderator with a 403 for anyone else).
String myForumsUserId(BuildContext context) =>
    _s(ProviderScope.containerOf(context, listen: false).read(userProvider)['user_id']);

/// The forums screen the drawer opens: the site's own «المنتديات» page, one board tree.
class ForumsScreen extends StatelessWidget {
  const ForumsScreen({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tr('Forums'))),
        body: const ForumsTab(),
      );
}

/// Forums: forum tree, a forum's threads and a thread's replies. New threads and replies go
/// through feed/forums/thread|reply; contract F adds edit/delete on one's own threads and
/// replies (with a confirm before delete), my-threads, and forums search. No subscribe: the
/// site has none.
class ForumsTab extends StatefulWidget {
  const ForumsTab({super.key});
  @override
  State<ForumsTab> createState() => _ForumsTabState();
}

class _ForumsTabState extends State<ForumsTab> {
  late Future<List<dynamic>> _f = _load();

  Future<List<dynamic>> _load() async {
    /* the site's own route: forums/list answers with `boards` and a `words` block. The old
       `feed/forums` still answers 200 with an empty `forums` list, which drew an empty page. */
    final r = await _read('forums/list', {'page': '1'});
    if (r['statusCode'] != 200) throw 'error';
    final d = r['body']['data'] is Map ? r['body']['data'] as Map : const {};
    _words = d['words'] is Map ? Map<String, dynamic>.from(d['words'] as Map) : const {};
    _insights = d['insights'] is Map ? Map<String, dynamic>.from(d['insights'] as Map) : const {};
    _online = List<dynamic>.from(d['online'] as List? ?? const []);
    return List<dynamic>.from(d['boards'] ?? const []);
  }

  Map<String, dynamic> _words = const {};
  Map<String, dynamic> _insights = const {};
  List<dynamic> _online = const [];
  String _word(String key, String fallback) {
    final v = _s(_words[key]).trim();
    return v.isEmpty ? fallback : v;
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
            title: Text(_s(f['name'] ?? f['forum_name'])),
            /* the site's board row carries the board's own description under its name, then the
               threads/replies counts in the page's own words */
            subtitle: Text([
              if (_s(f['description']).trim().isNotEmpty) _s(f['description']),
              '${_word('threads', tr('Threads'))} ${_s(f['threads'] ?? f['total_threads'])} · '
                  '${_word('replies', tr('Replies'))} ${_s(f['replies'] ?? f['total_replies'])}',
            ].join('\n')),
            isThreeLine: _s(f['description']).trim().isNotEmpty,
            onTap: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => ForumScreen(
                    forumId: _s(f['forum_id']),
                    title: _s(f['name'] ?? f['forum_name'])))),
          ));
          /* the live answer nests boards under `children`; `childs` was my guess and is kept
             only as a fallback */
          for (final ch in ((f['children'] ?? f['childs']) as List?) ?? const []) {
            add(ch as Map, depth + 1);
          }
        }
        final flat = <Map>[];
        void flatten(Map f, int depth) {
          flat.add({
            'forum_id': _s(f['forum_id']),
            'forum_name': _s(f['name'] ?? f['forum_name']),
            'depth': depth
          });
          for (final ch in ((f['children'] ?? f['childs']) as List?) ?? const []) {
            flatten(ch as Map, depth + 1);
          }
        }
        for (final f in s.data!) {
          final m = f as Map;
          add(Map.from(m), 0);
          flatten(m, 0);
        }
        if (items.isEmpty) {
          return EmptyState(
              key: const Key('forums_empty'),
              icon: Icons.forum_outlined,
              title: tr('Nothing here yet'));
        }
        items.insertAll(0, [
          ListTile(
            key: const Key('forums_search_entry'),
            leading: const Icon(Icons.search),
            title: Text(tr('Search forums')),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ForumSearchScreen(forums: flat))),
          ),
          ListTile(
            key: const Key('forums_my_threads'),
            leading: const Icon(Icons.person_outline),
            title: Text(tr('My threads')),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const MyThreadsScreen())),
          ),
          const Divider(),
        ]);
        /* the index closes with the page's own statistics and who is online */
        if (_insights.isNotEmpty) {
          items.add(Padding(
            key: const Key('forums_statistics'),
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                '${_word('statistics', tr('Statistics'))}: '
                '${_word('threads', tr('Threads'))} ${_s(_insights['threads'])} · '
                '${_word('replies', tr('Replies'))} ${_s(_insights['replies'])} · '
                '${_word('users', tr('Users'))} ${_s(_insights['users'])}',
                style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
            ),
          ));
        }
        if (_online.isNotEmpty) {
          items.add(Padding(
            key: const Key('forums_online'),
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                '${_word('online', tr('Online now'))}: '
                '${_online.map((u) => _s((u as Map)['user_fullname'] ?? u['user_name'])).where((n) => n.isNotEmpty).join('، ')}',
                style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
            ),
          ));
        }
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

  /// The answer's own `words` block, handed up so tiles and buttons use the page's wording.
  final void Function(Map words)? onWords;

  /// The whole answer, handed up for a screen that needs something outside the tiles.
  final void Function(Map head)? onHead;
  const _Paged({
    super.key,
    required this.query,
    required this.listKey,
    required this.tile,
    this.headerBuilder,
    this.onWords,
    this.onHead,
    this.path = 'forums/forum',
  });

  /// The site's own route for this list: `forums/forum` for a board's threads, `forums/thread` for
  /// one thread's replies.
  final String path;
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
      final r = debugForumsApi != null
          ? await debugForumsApi!(widget.path, q)
          : await sendAPIRequest(widget.path, queryParameters: q);
      if (r['statusCode'] != 200) throw 'error';
      final d = Map<String, dynamic>.from(r['body']['data'] as Map);
      _head = d;
      if (d['words'] is Map) widget.onWords?.call(Map<String, dynamic>.from(d['words'] as Map));
      widget.onHead?.call(d);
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

/// Edit/delete gate (contract F, shapes confirmed live): the site sends can_manage (1/0) on a
/// thread and on each reply - author or moderator. When a row carries can_manage it decides;
/// forum list rows do not carry it, so those fall back to author_id and the site's 403 still
/// guards the write.
bool _ownItem(BuildContext context, Map i) {
  if (i.containsKey('can_manage')) return isTrue(i['can_manage']);
  final a = _s(i['author_id']);
  return a.isNotEmpty && a == myForumsUserId(context);
}

/// A sheet whose fields scroll and whose action stays pinned, so the button can always be reached
/// on a short screen: the fields sit in a Flexible scroll view, the action row is fixed below it.
Widget _sheet(BuildContext ctx, {required List<Widget> fields, required Widget action}) {
  /* the sheet is capped against the window itself: isScrollControlled alone leaves it able to grow
     past the screen, which put Post off-screen on a 640px phone */
  return ConstrainedBox(
    constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.9),
    child: Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
    child: Column(mainAxisSize: MainAxisSize.min, children: [
      Flexible(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: fields),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
        child: Align(alignment: AlignmentDirectional.centerEnd, child: action),
      ),
    ]),
  ));
}

/// Edit sheet: same shape as the composer, prefilled. true = saved.
Future<bool> _editItem(BuildContext context, {required bool thread, required String idKey, required String id, required String title0, required String text0}) async {
  final title = TextEditingController(text: title0);
  final text = TextEditingController(text: text0);
  String? error;
  bool busy = false;
  final ok = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) => _sheet(ctx, fields: [
        if (thread)
          TextField(
              key: const ValueKey('forum-edit-title'),
              controller: title,
              maxLength: 255,
              decoration: InputDecoration(labelText: tr('Title'), border: const OutlineInputBorder())),
        const SizedBox(height: 8),
        TextField(
            key: const ValueKey('forum-edit-text'),
            controller: text,
            minLines: 4,
            maxLines: 8,
            decoration:
                InputDecoration(labelText: tr(thread ? 'Text' : 'Your reply'), border: const OutlineInputBorder())),
        if (error != null)
          Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(error!,
                  key: const ValueKey('forum-edit-error'),
                  style: TextStyle(color: Theme.of(ctx).colorScheme.error))),
      ], action: FilledButton(
        key: const ValueKey('forum-edit-save'),
        onPressed: busy
            ? null
            : () async {
                setS(() {
                  busy = true;
                  error = null;
                });
                try {
                  final r = await forumsWriter(thread ? 'feed/forums/thread/edit' : 'feed/forums/reply/edit',
                      {idKey: id, if (thread) 'title': title.text.trim(), 'text': text.text.trim()});
                  final code = r['statusCode'];
                  if (code == 200 && r['body'] is Map && r['body']['status'] == 'success') {
                    if (ctx.mounted) Navigator.of(ctx).pop(true);
                    return;
                  }
                  final msg = r['body'] is Map ? r['body']['message']?.toString() : null;
                  if ((code == 400 || code == 403) && msg != null && msg.isNotEmpty) {
                    error = msg;
                  } else {
                    /* unknown: the edit may have landed - say so instead of silently retrying */
                    error = tr('Not confirmed. Check the thread before trying again.');
                  }
                } catch (_) {
                  error = tr('Not confirmed. Check the thread before trying again.');
                }
                setS(() => busy = false);
              },
        child: Text(tr('Save')),
      )),
    ),
  );
  title.dispose();
  text.dispose();
  return ok == true;
}


/// Delete with an explicit confirm (contract F). true = deleted.
Future<bool> _deleteItem(BuildContext context, {required bool thread, required String idKey, required String id}) async {
  final yes = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(tr(thread ? 'Delete thread?' : 'Delete reply?')),
      content: Text(tr('This cannot be undone.')),
      actions: [
        TextButton(key: const ValueKey('forum-delete-cancel'), onPressed: () => Navigator.of(ctx).pop(false), child: Text(tr('Cancel'))),
        FilledButton(key: const ValueKey('forum-delete-confirm'), onPressed: () => Navigator.of(ctx).pop(true), child: Text(tr('Delete'))),
      ],
    ),
  );
  if (yes != true || !context.mounted) return false;
  try {
    final r = await forumsWriter(thread ? 'feed/forums/thread/delete' : 'feed/forums/reply/delete', {idKey: id});
    final code = r['statusCode'];
    if (code == 200 && r['body'] is Map && r['body']['status'] == 'success') return true;
    final msg = r['body'] is Map ? r['body']['message']?.toString() : null;
    final text = ((code == 400 || code == 403) && msg != null && msg.isNotEmpty) ? msg : tr('Not confirmed. Check the thread before trying again.');
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  } catch (_) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(tr('Not confirmed. Check the thread before trying again.'))));
  }
  return false;
}

/// Report is open to every reader, not only the author (contract: data/report).
Widget _reportMenu(BuildContext context,
    {required String handle, required String id, required String idKey}) {
  return PopupMenuButton<String>(
    key: ValueKey('forum-report-menu-$idKey-$id'),
    icon: const Icon(Icons.more_vert, size: 20),
    onSelected: (v) {
      if (v != 'report') return;
      showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        builder: (_) => DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.75,
          minChildSize: 0.5,
          maxChildSize: 0.95,
          builder: (_, controller) => ReportContentModal(id: id, handle: handle),
        ),
      );
    },
    itemBuilder: (_) => [
      PopupMenuItem(
        value: 'report',
        key: ValueKey('forum-report-$idKey-$id'),
        child: Text(tr('Report')),
      ),
    ],
  );
}

/// The Edit/Delete menu shown only on one's own rows.
Widget _ownMenu(BuildContext context,
    {required bool thread,
    required String idKey,
    required String id,
    required String title0,
    required String text0,
    Future<Map?> Function()? detail,
    required void Function(bool changed, bool deleted) onDone}) {
  return PopupMenuButton<String>(
    key: ValueKey('forum-own-menu-$idKey-$id'),
    icon: const Icon(Icons.more_vert, size: 20),
    onSelected: (v) async {
      if (v == 'edit') {
        var t = title0;
        var x = text0;
        if (detail != null) {
          /* a list row has no full text: read the thread before opening the sheet */
          Map? d;
          try {
            d = await detail();
          } catch (_) {
            d = null;
          }
          if (!context.mounted) return;
          if (d == null) {
            ScaffoldMessenger.of(context)
              ..hideCurrentSnackBar()
              ..showSnackBar(SnackBar(content: Text(tr('Could not load. Check your connection and try again.'))));
            return;
          }
          if (d.containsKey('can_manage') && !isTrue(d['can_manage'])) {
            ScaffoldMessenger.of(context)
              ..hideCurrentSnackBar()
              ..showSnackBar(SnackBar(content: Text(tr('You cannot edit this.'))));
            return;
          }
          t = _s(d['title'] ?? t);
          x = _s(d['text_edit'] ?? d['text_plain'] ?? x);
        }
        final ok = await _editItem(context, thread: thread, idKey: idKey, id: id, title0: t, text0: x);
        if (ok) onDone(true, false);
      } else {
        final gone = await _deleteItem(context, thread: thread, idKey: idKey, id: id);
        if (gone) onDone(true, true);
      }
    },
    itemBuilder: (ctx) => [
      PopupMenuItem(value: 'edit', key: ValueKey('forum-edit-$idKey-$id'), child: Text(tr('Edit'))),
      PopupMenuItem(value: 'delete', key: ValueKey('forum-delete-$idKey-$id'), child: Text(tr('Delete'))),
    ],
  );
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
      builder: (ctx, setS) => _sheet(ctx, fields: [
        if (thread)
          TextField(
              key: const ValueKey('forum-title'),
              controller: title,
              maxLength: 255,
              decoration: InputDecoration(labelText: tr('Title'), border: const OutlineInputBorder())),
        const SizedBox(height: 8),
        TextField(
            key: const ValueKey('forum-text'),
            controller: text,
            minLines: 4,
            maxLines: 8,
            decoration:
                InputDecoration(labelText: tr(thread ? 'Text' : 'Your reply'), border: const OutlineInputBorder())),
        if (error != null)
          Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(error!,
                  key: const ValueKey('forum-error'), style: TextStyle(color: Theme.of(ctx).colorScheme.error))),
      ], action: FilledButton(
        key: const ValueKey('forum-send'),
        onPressed: busy
            ? null
            : () async {
                setS(() {
                  busy = true;
                  error = null;
                });
                try {
                  /* the documented write seam, so the composer's request can be driven and
                     inspected like every other forums write */
                  final r = await forumsWriter(
                      path, {...ids, if (thread) 'title': title.text.trim(), 'text': text.text.trim()});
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
      )),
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
  Map _words = const {};
  String _word(String key, String fallback) {
    final v = _s(_words[key]).trim();
    return v.isEmpty ? fallback : v;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      floatingActionButton: FloatingActionButton.extended(
        key: const ValueKey('new-thread'),
        icon: const Icon(Icons.add),
        label: Text(_word('new_thread', tr('New thread'))),
        onPressed: () async {
          final created = await _compose(context, thread: true, path: 'feed/forums/thread', ids: {'forum_id': widget.forumId});
          if (created && mounted) setState(() => _rev++);
        },
      ),
      body: _Paged(
        key: ValueKey('threads-$_rev'),
        path: 'forums/forum',
        query: {'forum_id': widget.forumId, 'page': '1'},
        listKey: 'threads',
        onWords: (w) {
          if (mounted) setState(() => _words = w);
        },
        /* the board's own head: its name, its description, then its counts */
        headerBuilder: (h) {
          final f = (h['forum'] as Map?) ?? const {};
          return Padding(
            key: const Key('forum_head'),
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (_s(f['description']).trim().isNotEmpty) ...[
                Text(_s(f['description']), style: TextStyle(fontSize: 13, color: Theme.of(context).colorScheme.onSurfaceVariant)),
                const SizedBox(height: 4),
              ],
              const SizedBox(height: 6),
              Text(
                '${_s(f['threads'])} ${_word('threads', tr('Threads'))} · '
                '${_s(f['replies'])} ${_word('replies', tr('Replies'))}',
                style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
              const Divider(height: 20),
            ]),
          );
        },
        tile: (t) => InkWell(
          key: Key('thread_${_s(t['thread_id'])}'),
          onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => ThreadScreen(threadId: _s(t['thread_id'])))),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(_s(t['title']),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                  if (_s(t['snippet']).trim().isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(_s(t['snippet']),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, color: Theme.of(context).colorScheme.onSurfaceVariant)),
                  ],
                  const SizedBox(height: 6),
                  /* words first, then their number: right to left keeps each label beside its count */
                  Text(
                    '${_s(t['author_fullname'] ?? t['author_name'])} · '
                    '${_word('replies', tr('Replies'))} ${_s(t['replies'])} · '
                    '${_word('views', tr('Views'))} ${_s(t['views'])} · '
                    '${_word('last_reply', tr('Last reply'))} ${_ltr(_s(t['last_reply']))}',
                    style: TextStyle(fontSize: 11, color: Theme.of(context).colorScheme.onSurfaceVariant),
                  ),
                ]),
              ),
              _ownItem(context, t)
                  ? _ownMenu(context,
                      thread: true,
                      idKey: 'thread_id',
                      id: _s(t['thread_id']),
                      title0: _s(t['title']),
                      text0: _s(t['text_edit'] ?? t['text_plain'] ?? t['snippet']),
                      detail: () async {
                        final r = await _read('feed/forums', {'thread_id': _s(t['thread_id'])});
                        if (r['statusCode'] != 200 || r['body'] is! Map) return null;
                        final b = r['body'];
                        final d = b['data'];
                        return d is Map && d['thread'] is Map ? Map.from(d['thread'] as Map) : null;
                      },
                      onDone: (changed, deleted) {
                        if (changed) setState(() => _rev++);
                      })
                  : _reportMenu(context,
                      handle: 'forum_thread',
                      id: _s(t['thread_id']),
                      idKey: 'thread_id'),
            ]),
          ),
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
  String _title = '';
  Map _words = const {};
  String _word(String key, String fallback) {
    final v = _s(_words[key]).trim();
    return v.isEmpty ? fallback : v;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_title.isEmpty ? tr('Thread') : _title, maxLines: 1, overflow: TextOverflow.ellipsis)),
      floatingActionButton: FloatingActionButton.extended(
        key: const ValueKey('new-reply'),
        icon: const Icon(Icons.reply),
        label: Text(tr('Reply')),
        onPressed: () async {
          final created = await _compose(context, thread: false, path: 'feed/forums/reply', ids: {'thread_id': widget.threadId});
          if (created && mounted) setState(() => _rev++);
        },
      ),
      body: _Paged(
        key: ValueKey('replies-$_rev'),
        path: 'forums/thread',
        query: {'thread_id': widget.threadId, 'page': '1'},
        listKey: 'replies',
        onWords: (w) {
          if (mounted) setState(() => _words = w);
        },
        onHead: (h) {
          final t = (h['thread'] as Map?) ?? const {};
          final title = _s(t['title']);
          if (mounted && title.isNotEmpty && title != _title) setState(() => _title = title);
        },
        headerBuilder: (h) {
          final t = (h['thread'] as Map?) ?? const {};
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              /* the app bar already carries the thread's title, so the head starts with the author */
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Spacer(),
                if (!_ownItem(context, t))
                  _reportMenu(context,
                      handle: 'forum_thread',
                      id: _s(t['thread_id'].toString().isNotEmpty ? t['thread_id'] : widget.threadId),
                      idKey: 'thread_id'),
                if (_ownItem(context, t))
                  _ownMenu(context,
                      thread: true,
                      idKey: 'thread_id',
                      id: _s(t['thread_id'].toString().isNotEmpty ? t['thread_id'] : widget.threadId),
                      title0: _s(t['title']),
                      text0: _s(t['text_edit'] ?? t['text_plain']),
                      onDone: (changed, deleted) {
                        if (deleted) {
                          Navigator.of(context).pop(); /* the thread is gone */
                        } else if (changed) {
                          setState(() => _rev++);
                        }
                      }),
              ]),
              const SizedBox(height: 4),
              /* the thread row's own fields: author_fullname, time, views, and the body in `text` */
              Text('${_s(t['author_fullname'] ?? t['author_name'])} · ${_ltr(_s(t['time']))}',
                  style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
              const SizedBox(height: 4),
              Text('${_word('replies', tr('Replies'))} ${_s(t['replies'])} · '
                  '${_word('views', tr('Views'))} ${_s(t['views'])}',
                  style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
              const SizedBox(height: 10),
              Text(_s(t['text'] ?? t['text_plain'])),
              const Divider(height: 24),
            ]),
          );
        },
        /* a reply row carries user_fullname, user_picture and text - not the author_* names I
           guessed; the old keys stay as fallbacks */
        tile: (r) => ListTile(
          key: Key('reply_${_s(r['reply_id'])}'),
          leading: CircleAvatar(
              backgroundImage: _s(r['user_picture'] ?? r['author_picture']).startsWith('http')
                  ? NetworkImage(_s(r['user_picture'] ?? r['author_picture']))
                  : null),
          title: Text(_s(r['user_fullname'] ?? r['user_name'] ?? r['author_name']),
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
          subtitle: Text('${_s(r['text'] ?? r['text_plain'])}\n${_ltr(_s(r['time']))}',
              maxLines: 4, overflow: TextOverflow.ellipsis),
          trailing: _ownItem(context, r)
              ? _ownMenu(context,
                  thread: false,
                  idKey: 'reply_id',
                  id: _s(r['reply_id']),
                  title0: '',
                  text0: _s(r['text_edit'] ?? r['text'] ?? r['text_plain']),
                  onDone: (changed, deleted) {
                    if (changed) setState(() => _rev++);
                  })
              : _reportMenu(context,
                  handle: 'forum_reply',
                  id: _s(r['reply_id']),
                  idKey: 'reply_id'),
        ),
      ),
    );
  }
}

/// One's own threads (contract F): GET feed/forums/my-threads?offset -> data[], has_more.
/// offset is a page index; the first page sends none.
class MyThreadsScreen extends StatelessWidget {
  const MyThreadsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('My threads'))),
      body: _FlatPaged(
        endpoint: 'feed/forums/my-threads',
        listKey: const Key('my_threads_list'),
        tile: (t) => ListTile(
          key: Key('my_thread_${_s(t['thread_id'])}'),
          title: Text(_s(t['title']), maxLines: 2, overflow: TextOverflow.ellipsis),
          subtitle: Text('${_s(t['snippet'])}\n${_s(t['replies'])} ${tr('Replies')} · ${_s(t['views'])} ${tr('Views')}', maxLines: 3, overflow: TextOverflow.ellipsis),
          isThreeLine: true,
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ThreadScreen(threadId: _s(t['thread_id'])))),
        ),
      ),
    );
  }
}

/// A flat data[] + has_more paged list with a page-index offset (the shape my-threads and
/// forums search return, unlike the forum/thread reads which wrap rows in a data map).
class _FlatPaged extends StatefulWidget {
  final String endpoint;
  final Map<String, String> params;
  final Key listKey;
  final Widget Function(Map item) tile;
  const _FlatPaged({super.key, required this.endpoint, this.params = const {}, required this.listKey, required this.tile});

  @override
  State<_FlatPaged> createState() => _FlatPagedState();
}

class _FlatPagedState extends State<_FlatPaged> {
  final _items = <Map>[];
  bool _more = false, _busy = false, _err = false, _loaded = false;
  int _page = 0;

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
    final page = _page;
    try {
      final q = {...widget.params, if (page > 0) 'offset': '$page'};
      final r = await _read(widget.endpoint, q);
      if (r['statusCode'] != 200 || r['body'] is! Map || r['body']['data'] is! List) throw 'error';
      final got = (r['body']['data'] as List).whereType<Map>().toList();
      if (!mounted) return;
      setState(() {
        _items.addAll(got);
        _more = r['body']['has_more'] == true || r['body']['has_more'] == 1;
        _page = page + 1;
        _loaded = true;
      });
    } catch (_) {
      if (mounted) setState(() {
        _err = true;
        _loaded = true;
      });
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) return const Center(child: CircularProgressIndicator());
    if (_items.isEmpty) {
      if (_err) {
        return Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(tr('Could not load. Check your connection and try again.')),
          const SizedBox(height: 8),
          OutlinedButton(key: const Key('flat_retry'), onPressed: _next, child: Text(tr('Retry'))),
        ]));
      }
      return Center(child: Text(tr('No results'), key: const Key('flat_empty')));
    }
    return ListView(key: widget.listKey, children: [
      for (final i in _items) widget.tile(i),
      if (_err) Center(child: OutlinedButton(key: const Key('flat_retry'), onPressed: _next, child: Text(tr('Retry')))),
      if (_more && !_err)
        Center(
            child: TextButton(
                key: const Key('flat_more'),
                onPressed: _busy ? null : _next,
                child: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : Text(tr('Load more')))),
      const SizedBox(height: 24),
    ]);
  }
}

/// Forums search (contract F): GET feed/forums/search?q&type=threads|replies&forum_id=all|id&recursive=1&offset.
/// Replies come back as {reply_id, thread_id, forum_id, thread_title, snippet, time, author_id, author_name};
/// threads in the usual thread shape. recursive only makes sense with a chosen forum.
class ForumSearchScreen extends StatefulWidget {
  final List<Map> forums;
  const ForumSearchScreen({super.key, required this.forums});

  @override
  State<ForumSearchScreen> createState() => _ForumSearchScreenState();
}

class _ForumSearchScreenState extends State<ForumSearchScreen> {
  String _type = 'threads';
  String _forumId = 'all';
  bool _recursive = true;
  String _q = '';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('Search forums'))),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
          child: Column(children: [
            TextField(
              key: const Key('forum_search_q'),
              textInputAction: TextInputAction.search,
              onSubmitted: (v) => setState(() => _q = v.trim()),
              onChanged: (v) => setState(() => _q = v.trim()),
              decoration: InputDecoration(hintText: tr('Search forums'), prefixIcon: const Icon(Icons.search), border: const OutlineInputBorder(), isDense: true),
            ),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                child: SegmentedButton<String>(
                  key: const Key('forum_search_type'),
                  segments: [
                    ButtonSegment(value: 'threads', label: Text(tr('Threads'))),
                    ButtonSegment(value: 'replies', label: Text(tr('Replies'))),
                  ],
                  selected: {_type},
                  onSelectionChanged: (v) => setState(() => _type = v.first),
                ),
              ),
            ]),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  key: const Key('forum_search_forum'),
                  initialValue: _forumId,
                  decoration: InputDecoration(labelText: tr('Forum'), border: const OutlineInputBorder(), contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8)),
                  items: [
                    DropdownMenuItem(value: 'all', child: Text(tr('All forums'))),
                    for (final f in widget.forums)
                      DropdownMenuItem(
                          value: _s(f['forum_id']),
                          child: Padding(
                              padding: EdgeInsetsDirectional.only(start: 8.0 * (f['depth'] is int ? f['depth'] as int : 0)),
                              child: Text(_s(f['forum_name'])))),
                  ],
                  onChanged: (v) => setState(() => _forumId = v ?? 'all'),
                ),
              ),
            ]),
            if (_forumId != 'all')
              CheckboxListTile(
                key: const Key('forum_search_recursive'),
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(tr('Include sub-forums'), style: const TextStyle(fontSize: 13)),
                value: _recursive,
                onChanged: (v) => setState(() => _recursive = v ?? true),
              ),
          ]),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: _FlatPaged(
            key: ValueKey('fs_${_type}_$_forumId$_recursive$_q'),
            endpoint: 'feed/forums/search',
            listKey: const Key('forum_search_list'),
            params: {
              'q': _q,
              'type': _type,
              'forum_id': _forumId,
              if (_forumId != 'all' && _recursive) 'recursive': '1',
            },
            tile: (i) => _type == 'threads'
                ? ListTile(
                    key: Key('fs_thread_${_s(i['thread_id'])}'),
                    title: Text(_s(i['title']), maxLines: 2, overflow: TextOverflow.ellipsis),
                    subtitle: Text('${_s(i['snippet'])}\n${_s(i['author_name'])} · ${_s(i['replies'])} ${tr('Replies')}', maxLines: 3, overflow: TextOverflow.ellipsis),
                    isThreeLine: true,
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ThreadScreen(threadId: _s(i['thread_id'])))),
                  )
                : ListTile(
                    key: Key('fs_reply_${_s(i['reply_id'])}'),
                    title: Text(_s(i['thread_title']), maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text('${_s(i['snippet'])}\n${_s(i['author_name'])} · ${_s(i['time'])}', maxLines: 3, overflow: TextOverflow.ellipsis),
                    isThreeLine: true,
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ThreadScreen(threadId: _s(i['thread_id'])))),
                  ),
          ),
        ),
      ]),
    );
  }
}
