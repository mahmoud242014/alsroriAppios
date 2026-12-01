import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../utilities/functions.dart';

/// Create a page, group or event (Batch 4).
/// Options: GET feed/space/create_options?type=. The form is offered only when the server
/// says can_create is exactly 1; a 404 (module off) or any other read failure shows no form.
/// Submit: POST feed/space/create. 200 with data.id is created; 400/403/404 show the server's
/// message; anything else is unconfirmed (the create may have landed) with an explicit Retry,
/// never auto-resent.

/// Test seam: the options read. (type) -> response like sendAPIRequest.
Future<Map<String, dynamic>> Function(String type) debugSpaceCreateOptions =
    (type) => sendAPIRequest('feed/space/create_options', queryParameters: {'type': type});

/// Test seam: the create write. (body) -> response like sendAPIRequest.
Future<Map<String, dynamic>> Function(Map<String, dynamic> body) debugSpaceCreateSender =
    (body) => sendAPIRequest('feed/space/create', method: 'POST', body: body);

class SpaceCreateScreen extends StatefulWidget {
  /// page | group | event
  final String type;
  const SpaceCreateScreen({super.key, required this.type});

  @override
  State<SpaceCreateScreen> createState() => _SpaceCreateScreenState();
}

class _SpaceCreateScreenState extends State<SpaceCreateScreen> {
  bool _loading = true;
  bool _failed = false;
  bool _off = false; /* module off (404) */
  bool _allowed = false;
  List<Map<String, dynamic>> _cats = [];
  List<Map<String, dynamic>> _countries = [];
  List<Map<String, dynamic>> _langs = [];
  List<String> _privacyOptions = [];

  final _title = TextEditingController();
  final _username = TextEditingController();
  final _description = TextEditingController();
  final _location = TextEditingController();
  int? _category;
  int? _country;
  int? _language;
  String _privacy = 'public';
  DateTime? _start;
  DateTime? _end;
  bool _online = false;
  bool _busy = false;
  Map<String, dynamic>? _created;

  String get _typeName => tr(widget.type == 'page' ? 'Page' : widget.type == 'group' ? 'Group' : 'Event');

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await debugSpaceCreateOptions(widget.type);
      if (!mounted) return;
      if (r['statusCode'] == 404) return setState(() { _loading = false; _off = true; });
      final d = r['statusCode'] == 200 && r['body'] is Map ? r['body']['data'] : null;
      if (d is! Map) return setState(() { _loading = false; _failed = true; });
      setState(() {
        _loading = false;
        _allowed = d['can_create'] == 1 || d['can_create'] == true;
        _cats = [for (final x in (d['categories'] as List? ?? [])) if (x is Map) Map<String, dynamic>.from(x)];
        _countries = [for (final x in (d['countries'] as List? ?? [])) if (x is Map) Map<String, dynamic>.from(x)];
        _langs = [for (final x in (d['languages'] as List? ?? [])) if (x is Map) Map<String, dynamic>.from(x)];
        _privacyOptions = [for (final x in (d['privacy_options'] as List? ?? [])) x.toString()];
      });
    } catch (_) {
      if (mounted) setState(() { _loading = false; _failed = true; });
    }
  }

  String _fmt(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  Future<void> _pick(bool start) async {
    final now = DateTime.now();
    final date = await showDatePicker(context: context, initialDate: now.add(Duration(days: start ? 1 : 2)), firstDate: now, lastDate: now.add(const Duration(days: 730)));
    if (date == null || !mounted) return;
    final time = await showTimePicker(context: context, initialTime: const TimeOfDay(hour: 18, minute: 0));
    if (time == null) return;
    setState(() {
      final dt = DateTime(date.year, date.month, date.day, time.hour, time.minute);
      if (start) { _start = dt; } else { _end = dt; }
    });
  }

  bool get _valid {
    if (_title.text.trim().length < 3 || _category == null) return false;
    if (widget.type != 'event' && _username.text.trim().isEmpty) return false;
    if (widget.type == 'event' && (_start == null || _end == null)) return false;
    return true;
  }

  Future<void> _create() async {
    if (_busy || !_valid) return;
    setState(() => _busy = true);
    final body = <String, dynamic>{
      'type': widget.type,
      'title': _title.text.trim(),
      'category': _category,
      if (_country != null) 'country': _country,
      if (_language != null) 'language': _language,
      'description': _description.text.trim(),
      if (widget.type != 'event') 'username': _username.text.trim(),
      if (widget.type != 'page') 'privacy': _privacy,
      if (widget.type == 'event') ...{
        'start_date': _fmt(_start!),
        'end_date': _fmt(_end!),
        'is_online': _online,
        if (!_online) 'location': _location.text.trim(),
      },
    };
    try {
      final r = await debugSpaceCreateSender(body);
      if (!mounted) return;
      final code = r['statusCode'];
      final b = r['body'];
      final data = b is Map ? b['data'] : null;
      if (code == 200 && b is Map && b['status'] == 'success' && data is Map && data['id'] != null) {
        setState(() { _busy = false; _created = Map<String, dynamic>.from(data); });
        return;
      }
      setState(() => _busy = false);
      final msg = (b is Map ? b['message'] : null)?.toString();
      if ((code == 400 || code == 403 || code == 404) && msg != null && msg.isNotEmpty) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(msg)));
      } else {
        /* unknown: the space may exist now - re-sending could duplicate it, ask first */
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(
              content: Text(tr('Not confirmed. Check whether it was created before trying again.')),
              action: SnackBarAction(label: tr('Retry'), onPressed: _create)));
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
            content: Text(tr('Not confirmed. Check whether it was created before trying again.')),
            action: SnackBarAction(label: tr('Retry'), onPressed: _create)));
    }
  }

  Widget _dropdown(String label, int? value, List<Map<String, dynamic>> items, void Function(int?) onPick, {Key? key}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: DropdownButtonFormField<int>(
        key: key,
        initialValue: value,
        decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
        items: [for (final it in items) DropdownMenuItem(value: it['id'] as int?, child: Text('${it['name']}'))],
        onChanged: _busy ? null : onPick,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('${tr('Create')} $_typeName')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _off
              ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(tr('This section is not available'))))
              : _failed
                  ? Center(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Text(tr('Could not load')),
                        TextButton(key: const Key('create_load_retry'), onPressed: () => setState(() { _loading = true; _failed = false; _load(); }), child: Text(tr('Retry'))),
                      ]))
                  : !_allowed
                      ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(tr('Creating is not available for this account'))))
                      : _created != null
                          ? Center(
                              child: Column(mainAxisSize: MainAxisSize.min, children: [
                                const Icon(Icons.check_circle_outline, size: 48),
                                const SizedBox(height: 8),
                                Text(tr('Created'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                                Text('${_created!['type']} #${_created!['id']}', key: const Key('created_id')),
                                const SizedBox(height: 12),
                                FilledButton(onPressed: () => Navigator.of(context).pop(true), child: Text(tr('Done'))),
                              ]))
                          : ListView(padding: const EdgeInsets.all(16), children: [
                              TextField(
                                key: const Key('create_title'),
                                controller: _title,
                                decoration: InputDecoration(labelText: tr('Title'), border: const OutlineInputBorder()),
                                onChanged: (_) => setState(() {}),
                              ),
                              if (widget.type != 'event') ...[
                                const SizedBox(height: 10),
                                TextField(
                                  key: const Key('create_username'),
                                  controller: _username,
                                  decoration: InputDecoration(labelText: tr('Username'), border: const OutlineInputBorder()),
                                  onChanged: (_) => setState(() {}),
                                ),
                              ],
                              const SizedBox(height: 4),
                              _dropdown(tr('Category'), _category, _cats, (v) => setState(() => _category = v), key: const Key('create_category')),
                              _dropdown(tr('Country'), _country, _countries, (v) => setState(() => _country = v), key: const Key('create_country')),
                              _dropdown(tr('Language'), _language, _langs, (v) => setState(() => _language = v), key: const Key('create_language')),
                              if (widget.type != 'page' && _privacyOptions.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 6),
                                  child: DropdownButtonFormField<String>(
                                    key: const Key('create_privacy'),
                                    initialValue: _privacyOptions.contains(_privacy) ? _privacy : _privacyOptions.first,
                                    decoration: InputDecoration(labelText: tr('Privacy'), border: const OutlineInputBorder()),
                                    items: [for (final p in _privacyOptions) DropdownMenuItem(value: p, child: Text(tr(p == 'public' ? 'Public' : p == 'closed' ? 'Closed' : 'Secret')))],
                                    onChanged: _busy ? null : (v) => setState(() => _privacy = v!),
                                  ),
                                ),
                              if (widget.type == 'event') ...[
                                ListTile(
                                  key: const Key('create_start'),
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(tr('Start')),
                                  subtitle: Text(_start == null ? '-' : _fmt(_start!)),
                                  trailing: const Icon(Icons.calendar_today_outlined),
                                  onTap: _busy ? null : () => _pick(true),
                                ),
                                ListTile(
                                  key: const Key('create_end'),
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(tr('End')),
                                  subtitle: Text(_end == null ? '-' : _fmt(_end!)),
                                  trailing: const Icon(Icons.calendar_today_outlined),
                                  onTap: _busy ? null : () => _pick(false),
                                ),
                                SwitchListTile(
                                  key: const Key('create_online'),
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(tr('Online event')),
                                  value: _online,
                                  onChanged: _busy ? null : (v) => setState(() => _online = v),
                                ),
                                if (!_online)
                                  TextField(
                                    key: const Key('create_location'),
                                    controller: _location,
                                    decoration: InputDecoration(labelText: tr('Location'), border: const OutlineInputBorder()),
                                  ),
                              ],
                              const SizedBox(height: 6),
                              TextField(
                                key: const Key('create_description'),
                                controller: _description,
                                maxLines: 3,
                                decoration: InputDecoration(labelText: tr('Description'), border: const OutlineInputBorder()),
                              ),
                              const SizedBox(height: 14),
                              FilledButton(
                                key: const Key('create_submit'),
                                onPressed: _busy || !_valid ? null : _create,
                                child: Text(_busy ? tr('Saving') : tr('Create')),
                              ),
                            ]),
    );
  }
}
