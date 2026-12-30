import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../utilities/events_api.dart';
import '../../utilities/functions.dart';

/// Create or edit an event through `events/create` and `events/update`.
///
/// The site's own form asks for a title, a place, a start and an end, a category and a description,
/// and it refuses an end before its start. This form asks for the same and sends the same names
/// (`title, location, start_date, end_date, category_id, description, privacy`), with the dates in
/// the site's `yyyy-MM-dd HH:mm` shape.
///
/// [existing] is a row from `events/list`, when this form edits one instead of making a new one:
/// the fields it carries prefill the form and nothing is invented.
class EventWriteScreen extends StatefulWidget {
  final Map? existing;
  final List<Map> categories;

  const EventWriteScreen({super.key, this.existing, this.categories = const []});

  @override
  State<EventWriteScreen> createState() => _EventWriteScreenState();
}

class _EventWriteScreenState extends State<EventWriteScreen> {
  late final TextEditingController _title;
  late final TextEditingController _place;
  late final TextEditingController _desc;
  DateTime? _start;
  DateTime? _end;
  String? _category;
  bool _private = false;
  bool _busy = false;
  String? _error;

  bool get _editing => '${widget.existing?['event_id'] ?? ''}'.isNotEmpty;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _title = TextEditingController(text: '${e?['title'] ?? ''}');
    _place = TextEditingController(text: '${e?['place'] ?? e?['location'] ?? ''}');
    _desc = TextEditingController(text: '${e?['description'] ?? ''}');
    _category = e?['category_id'] == null ? null : '${e?['category_id']}';
    _private = '${e?['privacy'] ?? ''}' == 'private';
    _start = _parseDate(e?['start_date']);
    _end = _parseDate(e?['end_date']);
  }

  static DateTime? _parseDate(dynamic v) {
    if (v == null) return null;
    return DateTime.tryParse('$v');
  }

  @override
  void dispose() {
    _title.dispose();
    _place.dispose();
    _desc.dispose();
    super.dispose();
  }

  Future<void> _pick(bool start) async {
    final now = DateTime.now();
    final first = start ? now : (_start ?? now);
    final d = await showDatePicker(
      context: context,
      initialDate: (start ? _start : _end) ?? first,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 5),
    );
    if (d == null || !mounted) return;
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime((start ? _start : _end) ?? now),
    );
    if (t == null || !mounted) return;
    final at = DateTime(d.year, d.month, d.day, t.hour, t.minute);
    setState(() {
      if (start) {
        _start = at;
      } else {
        _end = at;
      }
      _error = null;
    });
  }

  Future<void> _save() async {
    final title = _title.text.trim();
    if (title.isEmpty) {
      setState(() => _error = tr('Give the event a title'));
      return;
    }
    if (_start == null || _end == null) {
      setState(() => _error = tr('Pick a start and an end'));
      return;
    }
    if (!_end!.isAfter(_start!)) {
      setState(() => _error = tr('The end has to be after the start'));
      return;
    }
    if ((_category ?? '').isEmpty) {
      setState(() => _error = tr('Pick a category'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final r = await EventsApi.save(
      id: '${widget.existing?['event_id'] ?? ''}',
      title: title,
      location: _place.text.trim(),
      startAt: _start!,
      endAt: _end!,
      categoryId: _category!,
      description: _desc.text,
      privacy: _private ? 'private' : 'public',
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (r.event == null) {
      /* the site's own words when it refused; the local check's key when the dates were the problem */
      setState(() => _error = r.said == 'end_before_start' ? tr('The end has to be after the start') : r.said);
      return;
    }
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(_editing ? tr('Edit event') : tr('Create event')),
        actions: [
          TextButton(
            key: const ValueKey('event_save'),
            onPressed: _busy ? null : _save,
            child: _busy
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : Text(tr('Save')),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          TextField(
            key: const ValueKey('event_title'),
            controller: _title,
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(labelText: tr('Event title'), border: const OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('event_place'),
            controller: _place,
            decoration: InputDecoration(labelText: tr('Place'), border: const OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: OutlinedButton.icon(
                key: const ValueKey('event_start'),
                onPressed: _busy ? null : () => _pick(true),
                icon: const Icon(Icons.event_available, size: 18),
                label: Text(_start == null ? tr('Start') : eventDate(_start!)),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                key: const ValueKey('event_end'),
                onPressed: _busy ? null : () => _pick(false),
                icon: const Icon(Icons.event_busy, size: 18),
                label: Text(_end == null ? tr('End') : eventDate(_end!)),
              ),
            ),
          ]),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            key: const ValueKey('event_category'),
            initialValue: _category,
            decoration: InputDecoration(labelText: tr('Category'), border: const OutlineInputBorder()),
            items: [
              for (final c in widget.categories)
                DropdownMenuItem(value: '${c['category_id'] ?? c['id']}', child: Text(cleanServerText('${c['category_name'] ?? c['name'] ?? ''}'))),
            ],
            onChanged: _busy ? null : (v) => setState(() => _category = v),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('event_description'),
            controller: _desc,
            maxLines: 4,
            decoration: InputDecoration(labelText: tr('Description'), border: const OutlineInputBorder()),
          ),
          SwitchListTile(
            key: const ValueKey('event_private'),
            value: _private,
            onChanged: _busy ? null : (v) => setState(() => _private = v),
            title: Text(tr('Private event')),
            subtitle: Text(tr('Only the people you invite see it')),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_error!, key: const ValueKey('event_error'), style: TextStyle(color: theme.colorScheme.error)),
            ),
        ],
      ),
    );
  }
}
