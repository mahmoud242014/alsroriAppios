import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../utilities/functions.dart';

/// Test hook: --dart-define=FX_COVER=<source> skips the picker (web fixture only; empty in normal builds).
const _fxPhoto = String.fromEnvironment('FX_COVER');

/// List a physical product on the viewer's own timeline through feed/product/publish, which
/// applies the website's own product checks. Not in the app: digital products, page/group/event
/// targets, custom fields, buying.
///
/// With [postId] set it edits that product instead, through feed/product/edit. The site takes the
/// text fields only there: photos, is_digital, product_url and product_file are refused from the
/// app, so this form never sends them and says where the photos are changed.
class ProductWriteScreen extends StatefulWidget {
  final List<Map> categories;

  /// The product as the site returned it, when this form edits one instead of publishing a new one.
  /// Read only: what it carries prefills the form, nothing is invented.
  final Map? existing;

  /// The post id being edited. Empty means this is a new product.
  final String postId;

  const ProductWriteScreen({super.key, required this.categories, this.existing, this.postId = ''});

  @override
  State<ProductWriteScreen> createState() => _ProductWriteScreenState();
}

class _ProductWriteScreenState extends State<ProductWriteScreen> {
  final _c = <String, TextEditingController>{};
  String? _cat, _status, _error;
  final _photos = <String>[];
  bool _busy = false, _uploading = false;

  bool get _editing => widget.postId.isNotEmpty;

  TextEditingController _t(String k) => _c.putIfAbsent(k, () => TextEditingController());

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    if (e == null) return;
    String v(List<String> keys) {
      for (final k in keys) {
        final raw = e[k];
        if (raw == null) continue;
        final t = raw.toString().trim();
        if (t.isNotEmpty) return t;
      }
      return '';
    }

    _t('name').text = v(['name', 'title']);
    _t('price').text = v(['price']);
    _t('quantity').text = v(['quantity', 'qty']);
    _t('location').text = v(['location']);
    _t('message').text = v(['message', 'text', 'description']);
    final cat = v(['category', 'category_id']);
    if (widget.categories.any((c) => '${c['id'] ?? c['category_id']}' == cat)) _cat = cat;
    final status = v(['status', 'condition']);
    if (status == 'new' || status == 'old') _status = status;
  }

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickPhoto() async {
    if (_photos.length >= 5) return;
    if (_fxPhoto.isNotEmpty) return setState(() => _photos.add('$_fxPhoto${_photos.length}'));
    final x = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (x == null || !mounted) return;
    final src = await uploadImage(context: context, file: x, handle: 'x-image', multiple: false, setUploadingState: (v) {
      if (mounted) setState(() => _uploading = v);
    });
    if (src != null && mounted) setState(() => _photos.add(src));
  }

  Future<void> _submit() async {
    if (_busy || _uploading) return;
    /* the text fields the site's edit route takes, and nothing else: photos and the digital-product
       fields are refused from the app, so they are not in this body at all */
    final body = <String, dynamic>{
      'name': _t('name').text.trim(),
      'price': _t('price').text.trim(),
      'quantity': _t('quantity').text.trim(),
      'category': _cat ?? '',
      'status': _status ?? '',
      'location': _t('location').text.trim(),
      'message': _t('message').text.trim(),
      if (!_editing) 'photos': _photos,
    };
    final qty = int.tryParse(body['quantity'].toString());
    final price = double.tryParse(body['price'].toString());
    if (body['name'].toString().isEmpty || qty == null || qty <= 0 || price == null || price < 0 || _cat == null || _status == null) {
      return setState(() => _error = tr('Fill in the name, a valid price (0 or more), a whole quantity, category and condition'));
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    String? error;
    try {
      final r = await sendAPIRequest(
        _editing ? 'feed/product/edit' : 'feed/product/publish',
        method: 'POST',
        body: _editing ? {...body, 'id': widget.postId} : body,
      );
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

  Widget _tf(String k, String label, {TextInputType? type, int lines = 1}) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextField(key: ValueKey('pw-$k'), controller: _t(k), keyboardType: type, minLines: lines, maxLines: lines, decoration: InputDecoration(labelText: tr(label), border: const OutlineInputBorder())),
      );

  Widget _dd(String k, String label, String? value, Map<String, String> items, void Function(String?) on) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: DropdownButtonFormField<String>(
          key: ValueKey('pw-$k'),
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
      appBar: AppBar(title: Text(tr(_editing ? 'Edit product' : 'Add a product'))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(tr('Physical products only. To sell a digital product, open the website.'), style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
        ),
        _tf('name', 'Product name'),
        Row(children: [
          Expanded(child: _tf('price', 'Price (EGP)', type: const TextInputType.numberWithOptions(decimal: true))),
          const SizedBox(width: 8),
          Expanded(child: _tf('quantity', 'Quantity', type: TextInputType.number)),
        ]),
        _dd('cat', 'Category', _cat, {for (final c in widget.categories) '${c['id']}': '${c['name']}'}, (v) => _cat = v),
        _dd('status', 'Condition', _status, {'new': tr('New'), 'old': tr('Used')}, (v) => _status = v),
        _tf('location', 'Location'),
        _tf('message', 'Description', lines: 4),
        if (_editing)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              tr('Photos are changed on the website.'),
              key: const ValueKey('pw-photos-note'),
              style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          )
        else
          OutlinedButton.icon(
            key: const ValueKey('pw-photo'),
            onPressed: (_uploading || _photos.length >= 5) ? null : _pickPhoto,
            icon: _uploading ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.photo),
            label: Text(_photos.isEmpty ? tr('Add photo') : '${tr('Photos')}: ${_photos.length}/5'),
          ),
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: const TextStyle(color: Colors.red))),
        const SizedBox(height: 16),
        FilledButton(
          key: const ValueKey('pw-submit'),
          onPressed: (_busy || _uploading) ? null : _submit,
          child: _busy
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : Text(tr(_editing ? 'Save' : 'Publish')),
        ),
      ]),
    );
  }
}
