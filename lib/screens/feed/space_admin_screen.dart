import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import 'dart:math';

import '../../utilities/functions.dart';

/// Replaceable in tests. Real calls go through sendAPIRequest (the site's feed/space/* routes).
Future<Map<String, dynamic>> Function(String endpoint, {String method, Map<String, dynamic>? body, Map<String, dynamic>? query}) spaceAdminApi =
    (endpoint, {method = 'GET', body, query}) => sendAPIRequest(endpoint, method: method, body: body, queryParameters: query);

String _s(dynamic v) => v == null ? '' : '$v';

/// A new write id (8-64 of [A-Za-z0-9_-]); the site replays the stored result when one is sent twice.
String _eid() {
  const abc = 'abcdefghijklmnopqrstuvwxyz0123456789';
  final r = Random.secure();
  return 'sa_${DateTime.now().millisecondsSinceEpoch}_${List.generate(10, (_) => abc[r.nextInt(abc.length)]).join()}';
}

/// Success is 200 with status "success"; a 4xx carries the site's message; anything else is unknown.
({Map? data, bool hasMore, String? error, bool unknown}) _readAdmin(Map<String, dynamic> r) {
  final b = r['body'];
  final c = r['statusCode'];
  if (c == 200 && b is Map && b['status'] == 'success') {
    return (data: b['data'] is Map ? b['data'] as Map : {'list': b['data']}, hasMore: b['has_more'] == true || b['has_more'] == 1 || b['has_more'] == '1', error: null, unknown: false);
  }
  if (c is int && c >= 400 && c < 500 && b is Map && b['message'] != null) return (data: null, hasMore: false, error: '${b['message']}', unknown: false);
  return (data: null, hasMore: false, error: null, unknown: true);
}

/// Manage a page, group or event the viewer administers (shown only when feed/space/info says can_manage):
/// edit the title and description, see members, answer join requests, add or remove admins.
/// Pages have no join requests. Nothing is re-sent after an unknown answer: the list is re-read instead.
class SpaceAdminScreen extends StatelessWidget {
  final String type, id, title;
  const SpaceAdminScreen({super.key, required this.type, required this.id, this.title = ''});

  @override
  Widget build(BuildContext context) {
    final tabs = <(String, String)>[
      ('info', tr('Info')),
      ('members', tr('Members')),
      if (type == 'group') ('requests', tr('Requests')), // pages and events have no join requests
      if (type != 'event') ('admins', tr('Admins')), // events have no admins list
    ];
    return DefaultTabController(
      length: tabs.length,
      child: Scaffold(
        appBar: AppBar(
          title: Text(title.isEmpty ? tr('Manage') : title, overflow: TextOverflow.ellipsis),
          bottom: TabBar(isScrollable: true, tabs: [for (final t in tabs) Tab(key: ValueKey('sa-tab-${t.$1}'), text: t.$2)]),
        ),
        body: TabBarView(children: [
          for (final t in tabs)
            t.$1 == 'info' ? _InfoForm(type: type, id: id, title: title) : _MemberList(type: type, id: id, filter: t.$1),
        ]),
      ),
    );
  }
}

class _InfoForm extends StatefulWidget {
  final String type, id, title;
  const _InfoForm({required this.type, required this.id, required this.title});
  @override
  State<_InfoForm> createState() => _InfoFormState();
}

class _InfoFormState extends State<_InfoForm> {
  late final _t = TextEditingController(text: widget.title);
  final _d = TextEditingController();
  bool _busy = false;
  String? _msg, _eventId;
  bool _ok = false;

  @override
  void dispose() {
    _t.dispose();
    _d.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy) return;
    final title = _t.text.trim();
    if (title.isEmpty) {
      return setState(() {
        _msg = tr('Enter a title.');
        _ok = false;
      });
    }
    setState(() {
      _busy = true;
      _msg = null;
    });
    String? m;
    var ok = false;
    try {
      final r = _readAdmin(await spaceAdminApi('feed/space/edit', method: 'POST', body: {'type': widget.type, 'id': widget.id, 'event_id': _eventId ??= _eid(), 'title': title, 'description': _d.text.trim()}));
      if (r.data != null) {
        ok = true;
        _eventId = null; // a saved edit is done; the next edit is a new write
        m = tr('Saved');
      } else {
        m = r.error ?? tr('Could not confirm. Check and try again.');
      }
    } catch (_) {
      m = tr('Could not confirm. Check and try again.');
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _msg = m;
      _ok = ok;
    });
  }

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(16), children: [
        TextField(key: const ValueKey('sa-title'), controller: _t, decoration: InputDecoration(labelText: tr('Title'), border: const OutlineInputBorder())),
        const SizedBox(height: 12),
        TextField(key: const ValueKey('sa-desc'), controller: _d, minLines: 3, maxLines: 6, decoration: InputDecoration(labelText: tr('Description'), border: const OutlineInputBorder())),
        if (_msg != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_msg!, key: const ValueKey('sa-msg'), style: TextStyle(color: _ok ? null : Theme.of(context).colorScheme.error))),
        const SizedBox(height: 12),
        FilledButton(key: const ValueKey('sa-save'), onPressed: _busy ? null : _save, child: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : Text(tr('Save'))),
      ]);
}

class _MemberList extends StatefulWidget {
  final String type, id, filter;
  const _MemberList({required this.type, required this.id, required this.filter});
  @override
  State<_MemberList> createState() => _MemberListState();
}

class _MemberListState extends State<_MemberList> with AutomaticKeepAliveClientMixin {
  final List<Map> _rows = [];
  int _page = 0;
  bool _more = false, _busy = false, _loadedOnce = false;
  String? _error, _note;
  final Set<String> _acting = {};

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _load(reset: true);
  }

  Future<void> _load({bool reset = false}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      if (reset) _page = 0;
    });
    String? err;
    try {
      final r = _readAdmin(await spaceAdminApi('feed/space/members', query: {'type': widget.type, 'id': widget.id, 'filter': widget.filter, if (_page > 0) 'offset': '$_page'}));
      if (r.data != null) {
        final l = r.data!['list'] ?? r.data!['members'];
        final got = [for (final e in (l is List ? l : const [])) if (e is Map) e];
        if (reset) _rows.clear();
        _rows.addAll(got);
        _more = r.hasMore;
        _page += 1;
      } else {
        err = r.error ?? tr('Could not load. Try again later.');
      }
    } catch (_) {
      err = tr('Could not load. Try again later.');
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _loadedOnce = true;
      _error = err;
    });
  }

  Future<void> _act(Map u, String action) async {
    final uid = _s(u['user_id']);
    if (_acting.contains(uid)) return;
    if (action == 'remove' || action == 'make_admin' || action == 'remove_admin') {
      final ok = await showDialog<bool>(
        context: context,
        builder: (_) => AlertDialog(
          key: const ValueKey('sa-confirm'),
          title: Text(tr(action == 'remove' ? 'Remove this person?' : action == 'make_admin' ? 'Make this person an admin?' : 'Remove this admin?')),
          content: Text(decodeHtmlEntities(_s(u['user_fullname']))),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: Text(tr('Cancel'))),
            FilledButton(key: const ValueKey('sa-confirm-yes'), onPressed: () => Navigator.pop(context, true), child: Text(tr('OK'))),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    setState(() {
      _acting.add(uid);
      _note = null;
    });
    String? note;
    var reload = false;
    try {
      final r = _readAdmin(await spaceAdminApi('feed/space/member', method: 'POST', body: {'type': widget.type, 'id': widget.id, 'user_id': uid, 'action': action, 'event_id': _eid()}));
      if (r.data != null) {
        _rows.removeWhere((e) => _s(e['user_id']) == uid); // it moves to another tab; the next read of that tab shows it there
      } else if (r.error != null) {
        note = r.error;
      } else {
        note = tr('Could not confirm. The list was re-read.'); // never re-sent: read the real state
        reload = true;
      }
    } catch (_) {
      note = tr('Could not confirm. The list was re-read.');
      reload = true;
    }
    if (!mounted) return;
    setState(() {
      _acting.remove(uid);
      _note = note;
    });
    if (reload) _load(reset: true);
  }

  Widget _buttons(Map u) {
    // the site has no member actions for events, and a super admin is never removed or demoted by the app
    if (widget.type == 'event' || isTrue(u['is_super_admin'])) return Text(_roleLabel(u));
    final busy = _acting.contains(_s(u['user_id']));
    Widget b(String key, String label, String action, {bool outlined = false}) {
      final f = busy ? null : () => _act(u, action);
      return outlined ? OutlinedButton(key: ValueKey('sa-$key-${u['user_id']}'), onPressed: f, child: Text(tr(label))) : FilledButton(key: ValueKey('sa-$key-${u['user_id']}'), onPressed: f, child: Text(tr(label)));
    }

    switch (widget.filter) {
      case 'requests':
        return Wrap(spacing: 8, runSpacing: 4, children: [b('approve', 'Approve', 'approve'), b('decline', 'Decline', 'decline', outlined: true)]);
      case 'admins':
        return Wrap(spacing: 8, runSpacing: 4, children: [b('unadmin', 'Remove admin', 'remove_admin', outlined: true)]);
      default:
        return Wrap(spacing: 8, runSpacing: 4, children: [
          b('admin', 'Make admin', 'make_admin', outlined: true),
          b('remove', 'Remove', 'remove', outlined: true),
        ]);
    }
  }

  String _roleLabel(Map u) {
    final st = _s(u['status']);
    return [if (_s(u['role']) == 'admin') tr('Admin'), if (st.isNotEmpty && st != 'approved') st].join(' - ');
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (!_loadedOnce && _busy) return const Center(child: CircularProgressIndicator());
    if (_error != null && _rows.isEmpty) {
      return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(_error!, key: const ValueKey('sa-error')),
        TextButton(key: const ValueKey('sa-retry'), onPressed: () => _load(reset: true), child: Text(tr('Retry'))),
      ]));
    }
    if (_rows.isEmpty) return Center(child: Text(tr('No one here yet.'), key: const ValueKey('sa-empty')));
    return ListView(children: [
      if (_note != null) Padding(padding: const EdgeInsets.all(12), child: Text(_note!, key: const ValueKey('sa-note'), style: TextStyle(color: Theme.of(context).colorScheme.error))),
      for (final u in _rows)
        ListTile(
          key: ValueKey('sa-row-${u['user_id']}'),
          leading: CircleAvatar(backgroundImage: _s(u['user_picture']).isEmpty ? null : NetworkImage(_s(u['user_picture'])), onBackgroundImageError: _s(u['user_picture']).isEmpty ? null : (_, __) {}, child: _s(u['user_picture']).isEmpty ? const Icon(Icons.person) : null),
          title: Text(decodeHtmlEntities(_s(u['user_fullname'])), maxLines: 2, overflow: TextOverflow.ellipsis),
          subtitle: _buttons(u),
        ),
      if (_more) TextButton(key: const ValueKey('sa-more'), onPressed: _busy ? null : _load, child: Text(tr('Load more'))),
      if (_error != null) Padding(padding: const EdgeInsets.all(12), child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
    ]);
  }
}
