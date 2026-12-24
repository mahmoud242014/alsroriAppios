import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import 'package:image_picker/image_picker.dart';

import '../../utilities/functions.dart';
import '../../widgets/post_engagement.dart' show decodeHtml;

/// Test seams: the cover picker+uploader (returns the data/upload photo path) and the two calls.
Future<String?> Function(BuildContext context) blogCoverPicker = (ctx) async {
  final x = await ImagePicker().pickImage(source: ImageSource.gallery);
  if (x == null) return null;
  return uploadImage(context: ctx, file: x, handle: 'x-image', multiple: false, setUploadingState: (_) {});
};
Future<Map<String, dynamic>> Function(Map<String, dynamic> body) blogPublishApi =
    (body) => sendAPIRequest('feed/blog/publish', method: 'POST', body: body);
Future<Map<String, dynamic>> Function(Map<String, dynamic> body) blogEditApi =
    (body) => sendAPIRequest('feed/blog/edit', method: 'POST', body: body);

/// Write a plain blog article (title, category, text) to the viewer's own timeline
/// through feed/blog/publish, which runs the website's own post_blog() rules.
/// Not in the app: tags, references, tips, paid or subscribers-only,
/// page/group/event targets.
///
/// With [postId] set it edits that article through feed/blog/edit instead. The site keeps the
/// value of every field the app does not send, so the edit sends only what the viewer changed:
/// an untouched field is never re-sent with an empty or guessed value.
class BlogWriteScreen extends StatefulWidget {
  final List<Map> categories;

  /// The article as the site returned it, when this form edits one instead of writing a new one.
  final Map? existing;

  /// The post id being edited. Empty means this is a new article.
  final String postId;

  const BlogWriteScreen({super.key, required this.categories, this.existing, this.postId = ''});

  @override
  State<BlogWriteScreen> createState() => _BlogWriteScreenState();
}

String _s(dynamic v) => v == null ? '' : '$v'.trim();

/// The site stores an article's text as HTML. The app's editor is plain text, so the article opens
/// as its own readable text rather than as markup, and saving it says so with `format: "text"`.
/// The whole text is used, never `text_snippet`: a snippet is cut, and saving one back would cut
/// the article with it.
String _plain(String html) {
  if (html.isEmpty) return '';
  var t = html.replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n');
  t = t.replaceAll(RegExp(r'</(p|div|h[1-6]|li)\s*>', caseSensitive: false), '\n');
  t = t.replaceAll(RegExp(r'<[^>]+>'), '');
  return decodeHtml(t).replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
}

class _BlogWriteScreenState extends State<BlogWriteScreen> {
  final _title = TextEditingController(), _text = TextEditingController();
  String? _cat, _error, _cover;
  bool _busy = false, _uploading = false;

  /// What the form opened with, so a field the viewer never touched is never sent.
  String _wasTitle = '', _wasText = '', _wasCat = '';

  bool get _editing => widget.postId.isNotEmpty;

  /// The categories to offer: the site's list, plus the article's own category when the list does
  /// not carry it, so the dropdown can show what the article is filed under instead of opening
  /// blank on a value it cannot render.
  List<Map> get _catItems {
    final out = [...widget.categories];
    final cat = _cat ?? '';
    if (cat.isEmpty) return out;
    if (out.any((c) => '${c['id']}' == cat)) return out;
    final nested = (widget.existing?['blog'] is Map) ? widget.existing!['blog'] as Map : const {};
    final name = _s(nested['category_name']);
    out.add({'id': cat, 'name': name.isEmpty ? tr('Current category') : name});
    return out;
  }

  @override
  void initState() {
    super.initState();
    if (!_editing) return;
    final e = widget.existing ?? const {};
    final nested = e['blog'] is Map ? Map<String, dynamic>.from(e['blog'] as Map) : const <String, dynamic>{};
    _title.text = _s(e['post_title'] ?? e['title'] ?? nested['title']);
    final raw = _s(e['text'] ?? nested['text'] ?? e['post_text']);
    _text.text = raw.isEmpty ? _s(nested['text_snippet'] ?? e['text_snippet']) : _plain(raw);
    final cat = _s(e['post_category'] ?? e['category'] ?? e['category_id'] ?? nested['category_id'] ?? nested['category']);
    _cat = cat.isEmpty ? null : cat;
    _cover = _s(e['post_cover'] ?? e['cover'] ?? nested['cover']);
    _wasTitle = _title.text.trim();
    _wasText = _text.text.trim();
    _wasCat = _cat ?? '';
  }

  @override
  void dispose() {
    _title.dispose();
    _text.dispose();
    super.dispose();
  }

  Future<void> _pickCover() async {
    if (_uploading || _busy) return;
    setState(() => _uploading = true);
    String? src;
    try {
      src = await blogCoverPicker(context);
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _uploading = false;
      if (src != null && src.isNotEmpty) _cover = src;
    });
  }

  /// The body for an edit: the id, then only the fields the viewer actually changed.
  Map<String, dynamic> _editBody() {
    final body = <String, dynamic>{'id': widget.postId};
    final title = _title.text.trim(), text = _text.text.trim();
    if (title != _wasTitle) body['title'] = title;
    if (text != _wasText) {
      body['text'] = text;
      /* the editor is plain text: the site is told so rather than guessing from the content */
      body['format'] = 'text';
    }
    if ((_cat ?? '') != _wasCat) body['category'] = _cat;
    return body;
  }

  String? _whyNot(Map<String, dynamic> body) {
    if (body.containsKey('title') && body['title'].toString().trim().length < 3) {
      return tr('Title must be at least 3 characters long. Please try another');
    }
    if (body.containsKey('text') && body['text'].toString().trim().isEmpty) {
      return tr('You must enter some text for your blog');
    }
    if (body.containsKey('category') && (body['category'] == null || '${body['category']}'.isEmpty)) {
      return tr('You must select valid category for your blog');
    }
    return null;
  }

  Future<void> _submit() async {
    if (_busy || _uploading) return;
    final Map<String, dynamic> body;
    if (_editing) {
      body = _editBody();
      if ((_cover ?? '').isNotEmpty && _cover != _s((widget.existing ?? const {})['post_cover'] ?? (widget.existing ?? const {})['cover'])) {
        body['cover'] = _cover;
      }
      if (body.length == 1) return setState(() => _error = tr('Nothing changed'));
    } else {
      body = {
        'title': _title.text.trim(),
        'text': _text.text.trim(),
        'category': _cat,
        if (_cover != null) 'cover': _cover,
      };
    }
    final why = _whyNot(body);
    if (why != null) return setState(() => _error = why);
    setState(() {
      _busy = true;
      _error = null;
    });
    String? error;
    try {
      final r = _editing ? await blogEditApi(body) : await blogPublishApi(body);
      if (r['statusCode'] != 200) {
        final b = r['body'];
        error = (b is Map ? (b['message'] ?? b['error']) : null)?.toString() ??
            tr(_editing ? 'Could not save' : 'Could not publish');
      }
    } catch (_) {
      error = tr(_editing ? 'Could not save' : 'Could not publish');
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr(_editing ? 'Edit article' : 'Write article'))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        TextField(key: const ValueKey('bw-title'), controller: _title, decoration: InputDecoration(labelText: tr('Title'), border: const OutlineInputBorder())),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          key: const ValueKey('bw-cat'),
          initialValue: _cat,
          decoration: InputDecoration(labelText: tr('Category'), border: const OutlineInputBorder()),
          items: [for (final c in _catItems) DropdownMenuItem(value: '${c['id']}', child: Text('${c['name']}'))],
          onChanged: (v) => setState(() => _cat = v),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          key: const ValueKey('bw-cover'),
          onPressed: (_uploading || _busy) ? null : _pickCover,
          icon: _uploading ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.photo),
          label: Text(_cover == null ? tr('Add cover photo') : tr('Cover photo added')),
        ),
        const SizedBox(height: 12),
        TextField(key: const ValueKey('bw-text'), controller: _text, minLines: 8, maxLines: 20, decoration: InputDecoration(labelText: tr('Text'), alignLabelWithHint: true, border: const OutlineInputBorder())),
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, key: const ValueKey('bw-error'), style: const TextStyle(color: Colors.red))),
        const SizedBox(height: 16),
        FilledButton(key: const ValueKey('bw-submit'), onPressed: _busy ? null : _submit, child: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : Text(tr(_editing ? 'Save' : 'Publish'))),
      ]),
    );
  }
}
