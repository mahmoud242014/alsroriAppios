import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../utilities/functions.dart';

/// Test hook: a build made with --dart-define=FX_COVER=<source> skips the picker and
/// uses that source (used only by the web fixture). Empty in every normal build.
const _fxCover = String.fromEnvironment('FX_COVER');

/// Post a job to the viewer's own timeline through feed/job/publish, which applies the
/// website's own job checks. Not in the app: page/group/event targets, custom fields.
/// One currency is used for both salary ends (the site allows two).
class JobWriteScreen extends StatefulWidget {
  final List<Map> categories;
  final List<Map> currencies;

  /// The job as the site's own listing returns it, when this form edits one instead of publishing
  /// a new one. Read only: the fields it carries prefill the form, nothing is invented.
  final Map? existing;

  /// The post id being edited. Empty means this is a new job.
  final String postId;
  const JobWriteScreen({super.key, required this.categories, required this.currencies, this.existing, this.postId = ''});

  @override
  State<JobWriteScreen> createState() => _JobWriteScreenState();
}

const _types = {'full_time': 'Full Time', 'part_time': 'Part Time', 'internship': 'Internship', 'volunteer': 'Volunteer', 'contract': 'Contract'};
const _pers = {'per_hour': 'Hour', 'per_day': 'Day', 'per_week': 'Week', 'per_month': 'Month', 'per_year': 'Year'};
const _qtypes = {'free_text': 'Free text', 'yes_no_question': 'Yes / No', 'multiple_choice': 'Multiple choice'};

class _JobWriteScreenState extends State<JobWriteScreen> {
  final _c = <String, TextEditingController>{};
  final _qType = <int, String>{1: 'free_text', 2: 'free_text', 3: 'free_text'};
  String? _cat, _cur, _per, _type, _cover, _error;
  bool _busy = false, _uploading = false;

  bool get _editing => widget.postId.isNotEmpty;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    if (e == null) return;
    String v(String k) => (e[k] ?? '').toString().trim();
    _t('title').text = v('title');
    _t('location').text = v('location');
    _t('description').text = v('description').isNotEmpty ? v('description') : v('text');
    _t('min').text = v('salary_minimum');
    _t('max').text = v('salary_maximum');
    final cat = v('category').isNotEmpty ? v('category') : v('category_id');
    if (widget.categories.any((c) => '${c['id']}' == cat)) _cat = cat;
    if (_types.containsKey(v('type'))) _type = v('type');
    if (_pers.containsKey(v('pay_salary_per'))) _per = v('pay_salary_per');
    final cur = e['salary_minimum_currency'];
    final code = cur is Map ? '${cur['code'] ?? ''}'.trim() : '${cur ?? ''}'.trim();
    final id = cur is Map ? '${cur['id'] ?? ''}'.trim() : '';
    for (final c in widget.currencies) {
      if ((id.isNotEmpty && '${c['id']}' == id) || (code.isNotEmpty && '${c['code']}' == code)) {
        _cur = '${c['id']}';
        break;
      }
    }
    if (v('cover_image').isNotEmpty) _cover = v('cover_image');
    /* the applicant questions the row already carries, so an edit shows them instead of blank
       boxes. A question that is not there stays empty and is not sent. */
    for (var i = 1; i <= 3; i++) {
      final title = v('question_${i}_title');
      final type = v('question_${i}_type');
      if (title.isNotEmpty) _t('q$i').text = title;
      if (_qtypes.containsKey(type)) _qType[i] = type;
      final choices = e['question_${i}_choices'];
      final asText = choices is List ? choices.join('\n') : '${choices ?? ''}'.trim();
      if (asText.isNotEmpty) _t('c$i').text = asText;
    }
  }

  TextEditingController _t(String k) => _c.putIfAbsent(k, () => TextEditingController());

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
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
      'salary_minimum': _t('min').text.trim(),
      'salary_maximum': _t('max').text.trim(),
      'salary_minimum_currency': _cur ?? '',
      'salary_maximum_currency': _cur ?? '',
      'pay_salary_per': _per ?? '',
      'type': _type ?? '',
      'category': _cat ?? '',
      'description': _t('description').text.trim(),
      'cover_image': _cover ?? '',
    };
    for (var i = 1; i <= 3; i++) {
      final q = _t('q$i').text.trim();
      if (q.isEmpty) continue;
      body['question_${i}_title'] = q;
      body['question_${i}_type'] = _qType[i];
      if (_qType[i] == 'multiple_choice') body['question_${i}_choices'] = _t('c$i').text.trim();
    }
    if (body['title'].toString().length < 3 || body['location'].toString().isEmpty || _cur == null || _per == null || _type == null || _cat == null || body['description'].toString().length < 32 || _cover == null) {
      return setState(() => _error = tr('Fill in every field, add a cover photo and a description of at least 32 characters'));
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    String? error;
    try {
      final r = await sendAPIRequest(_editing ? 'feed/job/edit' : 'feed/job/publish', method: 'POST', body: _editing ? {...body, 'id': widget.postId} : body);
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
        child: TextField(key: ValueKey('jw-$k'), controller: _t(k), keyboardType: type, minLines: lines, maxLines: lines, decoration: InputDecoration(labelText: tr(label), border: const OutlineInputBorder())),
      );

  Widget _dd(String k, String label, String? value, Map<String, String> items, void Function(String?) on) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: DropdownButtonFormField<String>(
          key: ValueKey('jw-$k'),
          initialValue: value,
          isExpanded: true,
          decoration: InputDecoration(labelText: tr(label), border: const OutlineInputBorder()),
          items: [for (final e in items.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
          onChanged: (v) => setState(() => on(v)),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_editing ? tr('Edit job') : tr('Post a job'))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        _tf('title', 'Job title'),
        _tf('location', 'Location'),
        _dd('cat', 'Category', _cat, {for (final c in widget.categories) '${c['id']}': '${c['name']}'}, (v) => _cat = v),
        _dd('type', 'Job type', _type, {for (final e in _types.entries) e.key: tr(e.value)}, (v) => _type = v),
        Row(children: [
          Expanded(child: _tf('min', 'Minimum salary', type: TextInputType.number)),
          const SizedBox(width: 8),
          Expanded(child: _tf('max', 'Maximum salary', type: TextInputType.number)),
        ]),
        Row(children: [
          Expanded(child: _dd('cur', 'Currency', _cur, {for (final c in widget.currencies) '${c['id']}': '${c['code']}'}, (v) => _cur = v)),
          const SizedBox(width: 8),
          Expanded(child: _dd('per', 'Pay period', _per, {for (final e in _pers.entries) e.key: tr(e.value)}, (v) => _per = v)),
        ]),
        _tf('description', 'Description', lines: 5),
        OutlinedButton.icon(
          key: const ValueKey('jw-cover'),
          onPressed: _uploading ? null : _pickCover,
          icon: _uploading ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.photo),
          label: Text(_cover == null ? tr('Add cover photo') : tr('Cover photo added')),
        ),
        const SizedBox(height: 12),
        Text(tr('Questions for applicants (optional)'), style: const TextStyle(fontWeight: FontWeight.w600)),
        for (var i = 1; i <= 3; i++) ...[
          const SizedBox(height: 8),
          _tf('q$i', 'Question $i'),
          _dd('qt$i', 'Answer type', _qType[i], {for (final e in _qtypes.entries) e.key: tr(e.value)}, (v) => _qType[i] = v ?? 'free_text'),
          if (_qType[i] == 'multiple_choice') _tf('c$i', 'Choices (one per line)', lines: 3),
        ],
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: const TextStyle(color: Colors.red))),
        const SizedBox(height: 16),
        FilledButton(key: const ValueKey('jw-submit'), onPressed: (_busy || _uploading) ? null : _submit, child: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : Text(_editing ? tr('Save') : tr('Publish'))),
      ]),
    );
  }
}
