import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../utilities/functions.dart';

/// Test hook: --dart-define=FX_COVER=<source> skips the picker (fixture builds only; empty in normal builds).
const _fxCover = String.fromEnvironment('FX_COVER');

/// Test seams: the two calls, replaceable without a site.
Future<Map<String, dynamic>> Function(Map<String, dynamic> body) fundingPublishApi =
    (body) => sendAPIRequest('feed/funding/publish', method: 'POST', body: body);
Future<Map<String, dynamic>> Function(Map<String, dynamic> body) fundingEditApi =
    (body) => sendAPIRequest('feed/funding/edit', method: 'POST', body: body);

/// Start a funding campaign through feed/funding/publish, which applies the site's own checks.
///
/// The cover has to be an upload of this viewer's own, never an outside URL, so the form uploads it
/// and sends the stored source. The site's refusals (`funding_enabled`, `can_raise_funding`,
/// `paid_funding_enabled`) are shown in its own words instead of a generic failure.
///
/// With [postId] set it edits that campaign through feed/funding/edit instead. The site keeps the
/// value of every field the app does not send, so the edit sends only what the viewer changed.
class FundingWriteScreen extends StatefulWidget {
  const FundingWriteScreen({super.key, this.existing, this.postId = ''});

  /// The campaign as the site returned it, when this form edits one.
  final Map? existing;

  /// The post id being edited. Empty means this is a new campaign.
  final String postId;

  /// Test seam: hands back an already-uploaded source instead of opening the picker.
  @visibleForTesting
  static Future<String?> Function()? coverUploader;

  @override
  State<FundingWriteScreen> createState() => _FundingWriteScreenState();
}

String _s(dynamic v) => v == null ? '' : '$v'.trim();

class _FundingWriteScreenState extends State<FundingWriteScreen> {
  final _title = TextEditingController();
  final _amount = TextEditingController();
  final _desc = TextEditingController();
  String _cover = '';
  String? _error;
  bool _busy = false, _uploading = false;

  /// What the form opened with, so a field the viewer never touched is never sent.
  String _wasTitle = '', _wasAmount = '', _wasDesc = '';

  bool get _editing => widget.postId.isNotEmpty;

  @override
  void initState() {
    super.initState();
    if (!_editing) return;
    final e = widget.existing ?? const {};
    final nested = e['funding'] is Map ? Map<String, dynamic>.from(e['funding'] as Map) : const <String, dynamic>{};
    _title.text = _s(e['title'] ?? nested['title']);
    _amount.text = _s(e['amount'] ?? nested['amount']);
    _desc.text = _s(e['description'] ?? e['text'] ?? nested['description']);
    _cover = _s(e['cover'] ?? e['cover_image'] ?? nested['cover']);
    _wasTitle = _title.text.trim();
    _wasAmount = _amount.text.trim();
    _wasDesc = _desc.text.trim();
  }

  @override
  void dispose() {
    _title.dispose();
    _amount.dispose();
    _desc.dispose();
    super.dispose();
  }

  Future<void> _pickCover() async {
    final seam = FundingWriteScreen.coverUploader;
    if (seam != null) {
      final src = await seam();
      if (src != null && mounted) setState(() => _cover = src);
      return;
    }
    if (_fxCover.isNotEmpty) return setState(() => _cover = _fxCover);
    final x = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (x == null || !mounted) return;
    final src = await uploadImage(context: context, file: x, handle: 'x-image', multiple: false, setUploadingState: (v) {
      if (mounted) setState(() => _uploading = v);
    });
    if (src != null && mounted) setState(() => _cover = src);
  }

  /// The body for an edit: the id, then only the fields the viewer actually changed.
  Map<String, dynamic> _editBody() {
    final body = <String, dynamic>{'id': widget.postId};
    if (_title.text.trim() != _wasTitle) body['title'] = _title.text.trim();
    if (_amount.text.trim() != _wasAmount) body['amount'] = _amount.text.trim();
    if (_desc.text.trim() != _wasDesc) body['description'] = _desc.text.trim();
    if (_cover.isNotEmpty) body['cover_image'] = _cover;
    return body;
  }

  String? _whyNot(Map<String, dynamic> body) {
    if (body.containsKey('title')) {
      final title = body['title'].toString().trim();
      if (title.length < 3 || title.length > 100) return tr('The title has to be between 3 and 100 characters');
    }
    if (body.containsKey('amount')) {
      final amount = double.tryParse(body['amount'].toString().trim());
      if (amount == null || amount <= 0) return tr('Write the amount you need');
    }
    if (body.containsKey('description')) {
      final desc = body['description'].toString().trim();
      if (desc.length < 32 || desc.length > 1000) return tr('The description has to be between 32 and 1000 characters');
    }
    if (!_editing && _cover.isEmpty) return tr('Add a cover picture');
    return null;
  }

  /// The site's own refusal codes, said plainly.
  String _refusal(String said) {
    if (said.contains('funding_enabled')) return tr('Funding is closed on this site right now.');
    if (said.contains('can_raise_funding')) return tr('Your account cannot raise funding on this site.');
    if (said.contains('paid_funding_enabled')) return tr('Funding here is paid from the wallet, which this app does not do.');
    if (said.isEmpty) return tr(_editing ? 'Could not save' : 'Could not publish');
    return said;
  }

  Future<void> _submit() async {
    if (_busy || _uploading) return;
    final Map<String, dynamic> body;
    if (_editing) {
      body = _editBody();
      if (body.length == 1) return setState(() => _error = tr('Nothing changed'));
    } else {
      body = {
        'title': _title.text.trim(),
        'amount': _amount.text.trim(),
        'description': _desc.text.trim(),
        'cover_image': _cover,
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
      final r = _editing ? await fundingEditApi(body) : await fundingPublishApi(body);
      if (r['statusCode'] != 200) {
        final b = r['body'];
        error = _refusal((b is Map ? (b['message'] ?? b['error']) : null)?.toString() ?? '');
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
      appBar: AppBar(title: Text(tr(_editing ? 'Edit campaign' : 'Start a campaign'))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        TextField(
          key: const ValueKey('fw-title'),
          controller: _title,
          maxLength: 100,
          decoration: InputDecoration(labelText: tr('Campaign title'), border: const OutlineInputBorder()),
        ),
        const SizedBox(height: 10),
        TextField(
          key: const ValueKey('fw-amount'),
          controller: _amount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: tr('Amount you need'), border: const OutlineInputBorder()),
        ),
        const SizedBox(height: 10),
        TextField(
          key: const ValueKey('fw-desc'),
          controller: _desc,
          minLines: 4,
          maxLines: 8,
          maxLength: 1000,
          decoration: InputDecoration(labelText: tr('Description'), border: const OutlineInputBorder()),
        ),
        OutlinedButton.icon(
          key: const ValueKey('fw-cover'),
          onPressed: _uploading ? null : _pickCover,
          icon: _uploading
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.image_outlined),
          label: Text(_cover.isEmpty ? tr('Add a cover picture') : tr('Cover added')),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(_error!, key: const ValueKey('fw-error'), style: const TextStyle(color: Colors.red)),
          ),
        const SizedBox(height: 16),
        FilledButton(
          key: const ValueKey('fw-submit'),
          onPressed: (_busy || _uploading) ? null : _submit,
          child: _busy
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : Text(tr(_editing ? 'Save' : 'Publish')),
        ),
      ]),
    );
  }
}
