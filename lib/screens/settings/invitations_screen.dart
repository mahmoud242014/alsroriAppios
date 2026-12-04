import 'dart:math';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../utilities/functions.dart';

/// Replaceable in tests. Real calls go through sendAPIRequest.
Future<Map<String, dynamic>> Function(String endpoint, {String method, Map<String, dynamic>? body}) invitationsApi =
    (endpoint, {method = 'GET', body}) => sendAPIRequest(endpoint, method: method, body: body);

String _s(dynamic v) => v == null ? '' : '$v';

/// event_id for a write: 8-64 of [A-Za-z0-9_-]. A retry after a rejected or unknown outcome
/// reuses the same id so the server returns the stored result.
String _eid() {
  const c = 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-';
  final r = Random.secure();
  return 'iv_${DateTime.now().millisecondsSinceEpoch}_${List.generate(10, (_) => c[r.nextInt(c.length)]).join()}';
}

/// Invitation codes (GET feed/invitations; POST .../generate and .../email). The site answers
/// 404 while its invitation system is disabled; the caller keeps the entry hidden then and this
/// screen shows a plain not-available state. An unknown answer is never re-sent: the list is
/// re-read and the same event_id is kept for a manual retry.
class InvitationsScreen extends StatefulWidget {
  const InvitationsScreen({super.key});
  @override
  State<InvitationsScreen> createState() => _InvitationsScreenState();
}

class _InvitationsScreenState extends State<InvitationsScreen> {
  List<Map> _codes = [];
  Map<String, dynamic> _stats = {};
  bool _loading = true, _canGenerate = false, _busy = false;
  String? _error, _note, _genEid, _emailEid;
  String? _selected;
  final _email = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    String? err;
    try {
      final r = await invitationsApi('feed/invitations');
      final b = r['body'];
      if (r['statusCode'] == 200 && b is Map && b['status'] == 'success' && b['data'] is Map) {
        final d = b['data'] as Map;
        _codes = [for (final e in (d['codes'] is List ? d['codes'] as List : const [])) if (e is Map) e];
        _stats = d['stats'] is Map ? Map<String, dynamic>.from(d['stats'] as Map) : {};
        _canGenerate = isTrue(d['can_generate']);
      } else if (r['statusCode'] == 404) {
        err = tr('Not available on this site.');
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

  Future<void> _post(String endpoint, Map<String, dynamic> body, String eidKey) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _note = null;
    });
    String? note;
    var reload = false;
    try {
      final r = await invitationsApi(endpoint, method: 'POST', body: body);
      final b = r['body'];
      final c = r['statusCode'];
      if (c == 200 && b is Map && b['status'] == 'success') {
        if (eidKey == 'gen') {
          _genEid = null;
          note = tr('Code created.');
        } else {
          _emailEid = null;
          note = tr('Invitation sent.');
          _email.clear();
        }
        reload = true;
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
      _busy = false;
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
        Text(_error!, key: const ValueKey('inv-error')),
        TextButton(key: const ValueKey('inv-retry'), onPressed: _load, child: Text(tr('Retry'))),
      ]));
    } else {
      final unused = [for (final c in _codes) if (!isTrue(c['used'])) c];
      body = ListView(padding: const EdgeInsets.all(16), children: [
        if (_note != null)
          Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(_note!, key: const ValueKey('inv-note'), style: TextStyle(color: Theme.of(context).colorScheme.error))),
        if (_stats.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              tr('Available: {a} - Generated: {g} - Used: {u}', namedArgs: {'a': _s(_stats['available']), 'g': _s(_stats['generated']), 'u': _s(_stats['used'])}),
              key: const ValueKey('inv-stats'),
            ),
          ),
        if (_canGenerate)
          FilledButton(
            key: const ValueKey('inv-gen'),
            onPressed: _busy ? null : () => _post('feed/invitations/generate', {'event_id': _genEid ??= _eid()}, 'gen'),
            child: Text(tr('New invitation code')),
          ),
        const SizedBox(height: 16),
        Text(tr('Send an invitation by email'), style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 8),
        TextField(
          key: const ValueKey('inv-email'),
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          decoration: InputDecoration(labelText: tr('Email'), border: const OutlineInputBorder()),
        ),
        if (unused.length > 1) ...[
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            key: const ValueKey('inv-pick'),
            initialValue: _selected,
            decoration: InputDecoration(labelText: tr('Code'), border: const OutlineInputBorder()),
            items: [for (final c in unused) DropdownMenuItem(value: _s(c['code']), child: Text(_s(c['code'])))],
            onChanged: (v) => setState(() => _selected = v),
          ),
        ],
        const SizedBox(height: 8),
        FilledButton.tonal(
          key: const ValueKey('inv-send'),
          onPressed: _busy
              ? null
              : () {
                  final em = _email.text.trim();
                  if (em.isEmpty) {
                    setState(() => _note = tr('Enter an email first.'));
                    return;
                  }
                  _post('feed/invitations/email', {'email': em, if (_selected != null) 'code': _selected, 'event_id': _emailEid ??= _eid()}, 'email');
                },
          child: Text(tr('Send invitation')),
        ),
        const SizedBox(height: 16),
        if (_codes.isEmpty)
          Center(child: Text(tr('Nothing to show here.'), key: const ValueKey('inv-empty')))
        else
          for (final c in _codes)
            ListTile(
              key: ValueKey('inv-code-${c['code']}'),
              contentPadding: EdgeInsets.zero,
              title: Text(_s(c['code'])),
              subtitle: Text(isTrue(c['used'])
                  ? tr('Used by {name} on {date}', namedArgs: {'name': _s(c['used_by']), 'date': _s(c['used_date'])})
                  : _s(c['created_date'])),
              trailing: isTrue(c['used'])
                  ? null
                  : IconButton(
                      key: ValueKey('inv-copy-${c['code']}'),
                      icon: const Icon(Icons.copy),
                      tooltip: tr('Copy link'),
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: _s(c['link'])));
                        setState(() => _note = tr('Copied.'));
                      },
                    ),
            ),
      ]);
    }
    return Scaffold(appBar: AppBar(title: Text(tr('Invitations'))), body: body);
  }
}
