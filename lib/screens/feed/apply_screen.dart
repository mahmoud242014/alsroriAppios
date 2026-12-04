import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import 'dart:io';

import 'package:file_picker/file_picker.dart';

import '../../utilities/functions.dart';

/// Test seams for the CV step. Pick returns a local path or null; upload is POST feed/cv/upload
/// (multipart field "file", optional name) and answers {data:{cv, size}}.
Future<({String path, String name})?> Function() cvPicker = () async {
  final r = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['pdf', 'doc', 'docx', 'txt']);
  final f = r?.files.single;
  if (f == null || f.path == null) return null;
  return (path: f.path!, name: f.name);
};
Future<Map<String, dynamic>> Function(String path, String name) cvUploader = (path, name) =>
    sendAPIRequest('feed/cv/upload', method: 'UPLOAD', body: <String, String>{'name': name}, files: [path]);
Future<int> Function(String path) cvSize = (path) => File(path).length();
Future<Map<String, dynamic>> Function(String endpoint, Map<String, dynamic> body) applyApi =
    (endpoint, body) => sendAPIRequest(endpoint, method: 'POST', body: body);
const kCvMaxBytes = 5 * 1024 * 1024;

/// Job application or course enrollment form. Posts to feed/job/apply or
/// feed/course/apply, which run the website's own checks (already applied, valid
/// email, required fields, job questions). CV upload is not in the app yet.
class ApplyScreen extends StatefulWidget {
  final bool job;
  final Map post;
  const ApplyScreen({super.key, required this.job, required this.post});

  @override
  State<ApplyScreen> createState() => _ApplyScreenState();
}

class _ApplyScreenState extends State<ApplyScreen> {
  final _c = <String, TextEditingController>{};
  final _answers = <int, String>{};
  bool _workNow = false, _busy = false, _done = false;
  String? _from, _to, _error;
  String? _cv, _cvName;
  bool _cvBusy = false;

  Map get _job => widget.post['job'] is Map ? widget.post['job'] as Map : {};

  TextEditingController _t(String k, [String initial = '']) => _c.putIfAbsent(k, () => TextEditingController(text: initial));

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  List<String> _options(int i) {
    final o = _job['question_${i}_options'];
    if (o is List) return o.map((e) => e.toString()).toList();
    final ch = (_job['question_${i}_choices'] ?? '').toString();
    return ch.isEmpty ? [] : ch.split(RegExp(r'\r?\n')).where((e) => e.isNotEmpty).toList();
  }

  /// A titled question the app cannot render must block submit, never be skipped.
  bool get _unsupportedQuestion {
    if (!widget.job) return false;
    for (var i = 1; i <= 3; i++) {
      if ((_job['question_${i}_title'] ?? '').toString().isEmpty) continue;
      final t = (_job['question_${i}_type'] ?? '').toString();
      if (t == 'free_text' || t == 'yes_no_question') continue;
      if (t == 'multiple_choice' && _options(i).isNotEmpty) continue;
      return true;
    }
    return false;
  }

  Future<void> _pickCv() async {
    if (_cvBusy || _busy) return;
    final f = await cvPicker();
    if (f == null || !mounted) return;
    final ext = f.name.contains('.') ? f.name.split('.').last.toLowerCase() : '';
    if (!const ['pdf', 'doc', 'docx', 'txt'].contains(ext)) {
      setState(() => _error = tr('The file type is not valid or not supported'));
      return;
    }
    setState(() {
      _cvBusy = true;
      _error = null;
    });
    String? err, cv;
    try {
      if (await cvSize(f.path) > kCvMaxBytes) {
        err = tr('The file size is so big, the maximum is 5 MB');
      } else {
        final r = await cvUploader(f.path, f.name);
        final b = r['body'];
        final d = b is Map ? b['data'] : null;
        if (r['statusCode'] == 200 && d is Map && '${d['cv'] ?? ''}'.isNotEmpty) {
          cv = '${d['cv']}';
        } else {
          err = (b is Map ? (b['message'] ?? b['error']) : null)?.toString() ?? tr('Could not upload your CV');
        }
      }
    } catch (_) {
      err = tr('Could not upload your CV');
    }
    if (!mounted) return;
    setState(() {
      _cvBusy = false;
      _error = err;
      if (cv != null) {
        _cv = cv;
        _cvName = f.name;
      }
    });
  }

  Future<void> _submit() async {
    if (_busy || _cvBusy || _unsupportedQuestion) return;
    final body = <String, dynamic>{
      'post_id': widget.post['post_id'].toString(),
      'name': _t('name').text.trim(),
      'location': _t('location').text.trim(),
      'phone': _t('phone').text.trim(),
      'email': _t('email').text.trim(),
    };
    if (widget.job) {
      if (_cv != null) body['cv'] = _cv;
      body['work_place'] = _t('work_place').text.trim();
      body['work_position'] = _t('work_position').text.trim();
      body['work_description'] = _t('work_description').text.trim();
      if (_from != null) body['work_from'] = _from;
      if (_to != null) body['work_to'] = _to;
      if (_workNow) body['work_now'] = '1';
      for (var i = 1; i <= 3; i++) {
        if ((_job['question_${i}_title'] ?? '').toString().isEmpty) continue;
        final type = (_job['question_${i}_type'] ?? '').toString();
        body['question_${i}_answer'] = type == 'free_text' ? _t('q$i').text.trim() : (_answers[i] ?? '');
      }
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    String? error;
    try {
      final r = await applyApi(widget.job ? 'feed/job/apply' : 'feed/course/apply', body);
      if (r['statusCode'] != 200) {
        final b = r['body'];
        error = (b is Map ? (b['message'] ?? b['error']) : null)?.toString() ?? tr('Could not submit');
      }
    } catch (_) {
      error = tr('Could not submit');
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = error;
      _done = error == null;
    });
  }

  Widget _field(String k, String label, {TextInputType? type, int lines = 1, String initial = ''}) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextField(
          key: ValueKey('ap-$k'),
          controller: _t(k, initial),
          keyboardType: type,
          maxLines: lines,
          decoration: InputDecoration(labelText: tr(label), border: const OutlineInputBorder()),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final years = [for (var y = DateTime.now().year; y >= 1970; y--) '$y'];
    return Scaffold(
      appBar: AppBar(title: Text(tr(widget.job ? 'Apply for this job' : 'Apply for this course'))),
      body: _done
          ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(tr('Your application has been submitted successfully'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 18))))
          : ListView(padding: const EdgeInsets.all(16), children: [
              _field('name', 'Name'),
              _field('location', 'Location'),
              _field('phone', 'Phone', type: TextInputType.phone),
              _field('email', 'Email', type: TextInputType.emailAddress),
              if (widget.job) ...[
                const SizedBox(height: 8),
                Row(children: [
                  OutlinedButton.icon(
                    key: const ValueKey('ap-cv'),
                    onPressed: (_cvBusy || _busy) ? null : _pickCv,
                    icon: _cvBusy ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.attach_file, size: 18),
                    label: Text(tr('Attach CV')),
                  ),
                  const SizedBox(width: 8),
                  if (_cvName != null) Expanded(child: Text(_cvName!, key: const ValueKey('ap-cv-name'), maxLines: 1, overflow: TextOverflow.ellipsis)),
                  if (_cv != null) IconButton(key: const ValueKey('ap-cv-clear'), icon: const Icon(Icons.close, size: 18), onPressed: () => setState(() { _cv = null; _cvName = null; })),
                ]),
                const SizedBox(height: 16),
                Text(tr('Work experience'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                _field('work_place', 'Work place'),
                _field('work_position', 'Position'),
                _field('work_description', 'Description', lines: 4),
                Row(children: [
                  Expanded(child: DropdownButtonFormField<String>(key: const ValueKey('ap-from'), initialValue: _from, decoration: InputDecoration(labelText: tr('From'), border: const OutlineInputBorder()), items: [for (final y in years) DropdownMenuItem(value: y, child: Text(y))], onChanged: (v) => setState(() => _from = v))),
                  const SizedBox(width: 10),
                  Expanded(child: DropdownButtonFormField<String>(key: const ValueKey('ap-to'), initialValue: _to, decoration: InputDecoration(labelText: tr('To'), border: const OutlineInputBorder()), items: [for (final y in years) DropdownMenuItem(value: y, child: Text(y))], onChanged: (v) => setState(() => _to = v))),
                ]),
                CheckboxListTile(contentPadding: EdgeInsets.zero, value: _workNow, onChanged: (v) => setState(() => _workNow = v ?? false), title: Text(tr('I currently work here'))),
                for (var i = 1; i <= 3; i++)
                  if ((_job['question_${i}_title'] ?? '').toString().isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(_job['question_${i}_title'].toString(), style: const TextStyle(fontWeight: FontWeight.w600)),
                    if ((_job['question_${i}_type'] ?? '') == 'free_text')
                      _field('q$i', 'Your answer', lines: 3)
                    else if ((_job['question_${i}_type'] ?? '') == 'yes_no_question')
                      Row(children: [
                        for (final v in const ['yes', 'no'])
                          Expanded(
                            child: RadioListTile<String>(key: ValueKey('ap-q$i-$v'), contentPadding: EdgeInsets.zero, value: v, groupValue: _answers[i], onChanged: (x) => setState(() => _answers[i] = x!), title: Text(tr(v == 'yes' ? 'Yes' : 'No'))),
                          ),
                      ])
                    else
                      for (final e in _options(i).asMap().entries)
                        RadioListTile<String>(key: ValueKey('ap-q$i-${e.key}'), contentPadding: EdgeInsets.zero, value: '${e.key}', groupValue: _answers[i], onChanged: (x) => setState(() => _answers[i] = x!), title: Text(e.value)),
                  ],
              ],
              if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: const TextStyle(color: Colors.red))),
              if (_unsupportedQuestion) Padding(padding: const EdgeInsets.only(top: 8), child: Text(tr('This job has a question the app cannot show yet. Open the website to apply.'), style: const TextStyle(color: Colors.red))),
              const SizedBox(height: 16),
              FilledButton(
                key: const ValueKey('ap-submit'),
                onPressed: (_busy || _unsupportedQuestion) ? null : _submit,
                child: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : Text(tr('Apply')),
              ),
            ]),
    );
  }
}
