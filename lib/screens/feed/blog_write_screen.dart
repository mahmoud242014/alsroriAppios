import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import 'package:image_picker/image_picker.dart';

import '../../utilities/functions.dart';

/// Test seams: the cover picker+uploader (returns the data/upload photo path) and the publish call.
Future<String?> Function(BuildContext context) blogCoverPicker = (ctx) async {
  final x = await ImagePicker().pickImage(source: ImageSource.gallery);
  if (x == null) return null;
  return uploadImage(context: ctx, file: x, handle: 'x-image', multiple: false, setUploadingState: (_) {});
};
Future<Map<String, dynamic>> Function(Map<String, dynamic> body) blogPublishApi =
    (body) => sendAPIRequest('feed/blog/publish', method: 'POST', body: body);

/// Write a plain blog article (title, category, text) to the viewer's own timeline
/// through feed/blog/publish, which runs the website's own post_blog() rules.
/// Not in the app: tags, references, tips, paid or subscribers-only,
/// page/group/event targets.
class BlogWriteScreen extends StatefulWidget {
  final List<Map> categories;
  const BlogWriteScreen({super.key, required this.categories});

  @override
  State<BlogWriteScreen> createState() => _BlogWriteScreenState();
}

class _BlogWriteScreenState extends State<BlogWriteScreen> {
  final _title = TextEditingController(), _text = TextEditingController();
  String? _cat, _error, _cover;
  bool _busy = false, _uploading = false;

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

  Future<void> _submit() async {
    if (_busy || _uploading) return;
    if (_title.text.trim().length < 3) return setState(() => _error = tr('Title must be at least 3 characters long. Please try another'));
    if (_text.text.trim().isEmpty) return setState(() => _error = tr('You must enter some text for your blog'));
    if (_cat == null) return setState(() => _error = tr('You must select valid category for your blog'));
    setState(() {
      _busy = true;
      _error = null;
    });
    String? error;
    try {
      final r = await blogPublishApi({'title': _title.text.trim(), 'text': _text.text.trim(), 'category': _cat, if (_cover != null) 'cover': _cover});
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('Write article'))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        TextField(key: const ValueKey('bw-title'), controller: _title, decoration: InputDecoration(labelText: tr('Title'), border: const OutlineInputBorder())),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          key: const ValueKey('bw-cat'),
          initialValue: _cat,
          decoration: InputDecoration(labelText: tr('Category'), border: const OutlineInputBorder()),
          items: [for (final c in widget.categories) DropdownMenuItem(value: '${c['id']}', child: Text('${c['name']}'))],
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
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: const TextStyle(color: Colors.red))),
        const SizedBox(height: 16),
        FilledButton(key: const ValueKey('bw-submit'), onPressed: _busy ? null : _submit, child: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : Text(tr('Publish'))),
      ]),
    );
  }
}
