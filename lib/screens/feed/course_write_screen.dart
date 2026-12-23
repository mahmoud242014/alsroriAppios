import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../utilities/functions.dart';

/// Test hook: --dart-define=FX_COVER=<source> skips the picker (web fixture only; empty in normal builds).
const _fxCover = String.fromEnvironment('FX_COVER');

/// Add a course to the viewer's own timeline through feed/course/publish, which applies the
/// website's own course checks. Not in the app: page/group/event targets, custom fields.
class CourseWriteScreen extends StatefulWidget {
  final List<Map> categories;
  final List<Map> currencies;

  /// The course as the site's own listing returns it, when this form edits one. Read only.
  final Map? existing;

  /// The post id being edited. Empty means this is a new course.
  final String postId;
  const CourseWriteScreen({super.key, required this.categories, required this.currencies, this.existing, this.postId = ''});

  @override
  State<CourseWriteScreen> createState() => _CourseWriteScreenState();
}

class _CourseWriteScreenState extends State<CourseWriteScreen> {
  final _c = <String, TextEditingController>{};
  String? _cat, _cur, _cover, _error;
  DateTime? _start, _end;
  bool _busy = false, _uploading = false;

  bool get _editing => widget.postId.isNotEmpty;

  DateTime? _parseDay(String v) {
    final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(v.trim());
    if (m == null) return null;
    return DateTime(int.parse(m.group(1)!), int.parse(m.group(2)!), int.parse(m.group(3)!));
  }

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    if (e == null) return;
    String v(String k) => (e[k] ?? '').toString().trim();
    _t('title').text = v('title');
    _t('location').text = v('location');
    _t('fees').text = v('fees');
    _t('description').text = v('description').isNotEmpty ? v('description') : v('text');
    final cat = v('category').isNotEmpty ? v('category') : v('category_id');
    if (widget.categories.any((c) => '${c['id']}' == cat)) _cat = cat;
    final cur = e['fees_currency'];
    final code = cur is Map ? '${cur['code'] ?? ''}'.trim() : '${cur ?? ''}'.trim();
    final id = cur is Map ? '${cur['id'] ?? ''}'.trim() : '';
    for (final c in widget.currencies) {
      if ((id.isNotEmpty && '${c['id']}' == id) || (code.isNotEmpty && '${c['code']}' == code)) {
        _cur = '${c['id']}';
        break;
      }
    }
    _start = _parseDay(v('start_date'));
    _end = _parseDay(v('end_date'));
    if (v('cover_image').isNotEmpty) _cover = v('cover_image');
  }

  TextEditingController _t(String k) => _c.putIfAbsent(k, () => TextEditingController());

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  String _d(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<void> _pickDate(bool start) async {
    final now = DateTime.now();
    final first = start ? now.add(const Duration(days: 1)) : (_start ?? now.add(const Duration(days: 1)));
    final r = await showDatePicker(context: context, initialDate: first, firstDate: first, lastDate: now.add(const Duration(days: 3650)));
    if (r == null || !mounted) return;
    setState(() {
      if (start) {
        _start = r;
        if (_end != null && _end!.isBefore(r)) _end = null;
      } else {
        _end = r;
      }
    });
  }

  Future<void> _pickCover() async {
    if (_fxCover.isNotEmpty) return setState(() => _cover = _fxCover);
    final x = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (x == null || !mounted) return;
    final src = await uploadImage(context: context, file: x, handle: 'x-image', multiple: false, setUploadingState: (v) {
      if (mounted) setState(() => _uploading = v);
    });
    if (src != null && mounted) setState(() => _cover = src);
  }

  Future<void> _submit() async {
    if (_busy || _uploading) return;
    final body = <String, dynamic>{
      'title': _t('title').text.trim(),
      'location': _t('location').text.trim(),
      'fees': _t('fees').text.trim(),
      'fees_currency': _cur ?? '',
      'start_date': _start == null ? '' : _d(_start!),
      'end_date': _end == null ? '' : _d(_end!),
      'category': _cat ?? '',
      'description': _t('description').text.trim(),
      'cover_image': _cover ?? '',
    };
    if (body['title'].toString().length < 3 || body['location'].toString().isEmpty || body['fees'].toString().isEmpty || _cur == null || _start == null || _end == null || _cat == null || body['description'].toString().length < 32 || _cover == null) {
      return setState(() => _error = tr('Fill in every field, add a cover photo and a description of at least 32 characters'));
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    String? error;
    try {
      final r = await sendAPIRequest(_editing ? 'feed/course/edit' : 'feed/course/publish', method: 'POST', body: _editing ? {...body, 'id': widget.postId} : body);
      if (r['statusCode'] != 200) {
        final b = r['body'];
        error = (b is Map ? (b['message'] ?? b['error']) : null)?.toString() ?? tr('Could not publish');
      }
    } catch (_) {
      error = tr('Could not publish');
    }
    if (!mounted) return;
    if (error == null) {
      Navigator.of(context).pop(true);
    } else {
      setState(() {
        _busy = false;
        _error = error;
      });
    }
  }

  Widget _tf(String k, String label, {TextInputType? type, int lines = 1}) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextField(key: ValueKey('cw-$k'), controller: _t(k), keyboardType: type, minLines: lines, maxLines: lines, decoration: InputDecoration(labelText: tr(label), border: const OutlineInputBorder())),
      );

  Widget _dd(String k, String label, String? value, Map<String, String> items, void Function(String?) on) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: DropdownButtonFormField<String>(
          key: ValueKey('cw-$k'),
          initialValue: value,
          isExpanded: true,
          decoration: InputDecoration(labelText: tr(label), border: const OutlineInputBorder()),
          items: [for (final e in items.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
          onChanged: (v) => setState(() => on(v)),
        ),
      );

  Widget _date(String k, String label, DateTime? v, bool start) => Expanded(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: OutlinedButton(key: ValueKey('cw-$k'), onPressed: () => _pickDate(start), child: Text(v == null ? tr(label) : _d(v))),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_editing ? tr('Edit course') : tr('Add a course'))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        _tf('title', 'Course title'),
        _tf('location', 'Location'),
        _dd('cat', 'Category', _cat, {for (final c in widget.categories) '${c['id']}': '${c['name']}'}, (v) => _cat = v),
        Row(children: [
          Expanded(child: _tf('fees', 'Fees', type: TextInputType.number)),
          const SizedBox(width: 8),
          Expanded(child: _dd('cur', 'Currency', _cur, {for (final c in widget.currencies) '${c['id']}': '${c['code']}'}, (v) => _cur = v)),
        ]),
        Row(children: [_date('start', 'Start date', _start, true), const SizedBox(width: 8), _date('end', 'End date', _end, false)]),
        _tf('description', 'Description', lines: 5),
        OutlinedButton.icon(
          key: const ValueKey('cw-cover'),
          onPressed: _uploading ? null : _pickCover,
          icon: _uploading ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.photo),
          label: Text(_cover == null ? tr('Add cover photo') : tr('Cover photo added')),
        ),
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: const TextStyle(color: Colors.red))),
        const SizedBox(height: 16),
        FilledButton(key: const ValueKey('cw-submit'), onPressed: (_busy || _uploading) ? null : _submit, child: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : Text(_editing ? tr('Save') : tr('Publish'))),
      ]),
    );
  }
}
