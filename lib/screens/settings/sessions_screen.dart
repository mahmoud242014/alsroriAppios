import 'dart:math';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../utilities/functions.dart';

/// Replaceable in tests. Real calls go through sendAPIRequest.
Future<Map<String, dynamic>> Function(String endpoint, {String method, Map<String, dynamic>? body}) sessionsApi =
    (endpoint, {method = 'GET', body}) => sendAPIRequest(endpoint, method: method, body: body);

String _s(dynamic v) => v == null ? '' : '$v';

/// event_id for a write: 8-64 of [A-Za-z0-9_-]. One id per session revoke; a retry after a
/// rejected or unknown outcome reuses the same id so the server returns the stored result.
String _eid() {
  const c = 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-';
  final r = Random.secure();
  return 'ss_${DateTime.now().millisecondsSinceEpoch}_${List.generate(10, (_) => c[r.nextInt(c.length)]).join()}';
}

/// Where the account is signed in (GET feed/settings/sessions) and sign-out of one other session
/// (POST feed/settings/session/revoke {session_id}). The current session cannot be revoked here.
/// An unknown answer is never re-sent: the list is re-read to show the real state.
class SessionsScreen extends StatefulWidget {
  const SessionsScreen({super.key});
  @override
  State<SessionsScreen> createState() => _SessionsScreenState();
}

class _SessionsScreenState extends State<SessionsScreen> {
  List<Map> _rows = [];
  bool _loading = true;
  bool _currentKnown = true;
  String? _error, _note;
  final Set<String> _busy = {};
  final Map<String, String> _eids = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    String? err;
    try {
      final r = await sessionsApi('feed/settings/sessions');
      final b = r['body'];
      if (r['statusCode'] == 200 && b is Map && b['status'] == 'success' && b['data'] is List) {
        _rows = [for (final e in (b['data'] as List)) if (e is Map) e];
        // When the site cannot identify the current session it says so; sign-out buttons hide.
        if (b.containsKey('current_known')) _currentKnown = isTrue(b['current_known']);
      } else if (r['statusCode'] == 404) {
        err = tr('This service is not available right now.');
      } else {
        err = tr('Could not load. Try again later.');
      }
    } catch (_) {
      err = tr('Could not load. Try again later.');
    }
    if (!mounted) return;
    setState(() {
      _loading = false;
      _error = err;
    });
  }

  Future<void> _revoke(Map s) async {
    final id = _s(s['session_id']);
    if (id.isEmpty || _busy.contains(id)) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        key: const ValueKey('ss-confirm'),
        title: Text(tr('Sign out this session?')),
        content: Text(_s(s['device'])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(tr('Cancel'))),
          FilledButton(key: const ValueKey('ss-confirm-yes'), onPressed: () => Navigator.pop(context, true), child: Text(tr('Sign out'))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() {
      _busy.add(id);
      _note = null;
    });
    final eid = _eids[id] ??= _eid();
    String? note;
    var reload = false;
    try {
      final r = await sessionsApi('feed/settings/session/revoke', method: 'POST', body: {'session_id': id, 'event_id': eid});
      final b = r['body'];
      final c = r['statusCode'];
      if (c == 200 && b is Map && b['status'] == 'success') {
        _rows.removeWhere((e) => _s(e['session_id']) == id);
        _eids.remove(id);
      } else if (c is int && c >= 400 && c < 500 && b is Map && b['message'] != null) {
        note = '${b['message']}';
      } else {
        note = tr('Could not confirm. The list was re-read.');
        reload = true;
      }
    } catch (_) {
      note = tr('Could not confirm. The list was re-read.');
      reload = true;
    }
    if (!mounted) return;
    setState(() {
      _busy.remove(id);
      _note = note;
    });
    if (reload) _load();
  }

  @override
  Widget build(BuildContext context) {
    Widget body;
    if (_loading) {
      body = const Center(child: CircularProgressIndicator());
    } else if (_error != null) {
      body = Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(_error!, key: const ValueKey('ss-error')),
        TextButton(key: const ValueKey('ss-retry'), onPressed: _load, child: Text(tr('Retry'))),
      ]));
    } else if (_rows.isEmpty) {
      body = Center(child: Text(tr('Nothing to show here.'), key: const ValueKey('ss-empty')));
    } else {
      body = ListView(children: [
        if (_note != null) Padding(padding: const EdgeInsets.all(12), child: Text(_note!, key: const ValueKey('ss-note'), style: TextStyle(color: Theme.of(context).colorScheme.error))),
        for (final s in _rows)
          ListTile(
            key: ValueKey('ss-row-${s['session_id']}'),
            leading: Icon(isTrue(s['current']) ? Icons.smartphone : Icons.devices_other),
            title: Text(_s(s['device']).isEmpty ? tr('Unknown device') : decodeHtmlEntities(_s(s['device'])), maxLines: 2, overflow: TextOverflow.ellipsis),
            subtitle: Text([if (isTrue(s['current'])) tr('This device'), _s(s['type']), _s(s['ip_masked']), _s(s['last_active'])].where((e) => e.isNotEmpty).join(' - ')),
            trailing: isTrue(s['current']) || !_currentKnown
                ? null
                : TextButton(key: ValueKey('ss-out-${s['session_id']}'), onPressed: _busy.contains(_s(s['session_id'])) ? null : () => _revoke(s), child: Text(tr('Sign out'))),
          ),
      ]);
    }
    return Scaffold(appBar: AppBar(title: Text(tr('Active sessions'))), body: body);
  }
}
