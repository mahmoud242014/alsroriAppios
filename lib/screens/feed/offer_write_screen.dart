import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:image_picker/image_picker.dart';

import '../../utilities/functions.dart';
import 'offers_screen.dart' show OffersScreen;

/// Test hook: --dart-define=FX_COVER=<source> skips the picker (fixture builds only; empty in normal builds).
const _fxPhoto = String.fromEnvironment('FX_COVER');

/// Create an offer through feed/offer/publish, which applies the site's own checks: a title of
/// 3-100, a description of 32-1000, at least one picture and at most ten, a percentage between 1
/// and 99, and an end date after today when one is given.
///
/// Only the fields the chosen discount type uses are sent with a value; the rest go as empty
/// strings, the shape the route documents.
/// Test seams: the two calls, replaceable without a site.
Future<Map<String, dynamic>> Function(Map<String, dynamic> body) offerPublishApi =
    (body) => sendAPIRequest('feed/offer/publish', method: 'POST', body: body);
Future<Map<String, dynamic>> Function(Map<String, dynamic> body) offerEditApi =
    (body) => sendAPIRequest('feed/offer/edit', method: 'POST', body: body);

class OfferWriteScreen extends StatefulWidget {
  /// The categories the site sent, id and name. Empty means the form falls back to the site's own
  /// eleven, so the picker is never empty.
  final List<Map> categories;

  /// The offer as the site returned it, when this form edits one instead of creating one.
  final Map? existing;

  /// The post id being edited. Empty means this is a new offer.
  final String postId;

  const OfferWriteScreen({super.key, this.categories = const [], this.existing, this.postId = ''});

  /// Test seam: hands back an already-uploaded source instead of opening the picker.
  @visibleForTesting
  static Future<String?> Function()? photoUploader;

  @override
  State<OfferWriteScreen> createState() => _OfferWriteScreenState();
}

const _types = <String, String>{
  'discount_percent': 'Discount percent',
  'discount_amount': 'Discount amount',
  'buy_get_discount': 'Buy one, get one',
  'spend_get_off': 'Spend and get off',
  'free_shipping': 'Free shipping',
};

class _OfferWriteScreenState extends State<OfferWriteScreen> {
  final _title = TextEditingController();
  final _desc = TextEditingController();
  final _percent = TextEditingController();
  final _discountAmount = TextEditingController();
  final _buyX = TextEditingController();
  final _getY = TextEditingController();
  final _spendX = TextEditingController();
  final _amountY = TextEditingController();
  final _price = TextEditingController();
  String _type = 'discount_percent';

  /// The site's categories when it sent them, its own eleven otherwise.
  List<(String, String)> get _cats {
    final out = <(String, String)>[];
    for (final c in widget.categories) {
      final id = '${c['id'] ?? ''}'.trim();
      final name = '${c['name'] ?? ''}'.trim();
      if (id.isNotEmpty && name.isNotEmpty) out.add((id, name));
    }
    return out.isNotEmpty ? out : OffersScreen.categories;
  }
  String _cat = '';
  DateTime? _end;
  final _photos = <String>[];
  String? _error;
  bool _busy = false, _uploading = false;

  /// What the form opened with, so a field the viewer never touched is never sent: the site keeps
  /// the current value of anything left out.
  final _was = <String, String>{};

  bool get _editing => widget.postId.isNotEmpty;

  @override
  void initState() {
    super.initState();
    if (!_editing) return;
    final e = widget.existing ?? const {};
    String s(dynamic v) => v == null ? '' : '$v'.trim();
    _title.text = s(e['title']);
    _desc.text = s(e['description']);
    _price.text = s(e['price']);
    final type = s(e['discount_type']);
    if (_types.containsKey(type)) _type = type;
    _percent.text = s(e['discount_percent']);
    _discountAmount.text = s(e['discount_amount']);
    _buyX.text = s(e['buy_x']);
    _getY.text = s(e['get_y']);
    _spendX.text = s(e['spend_x']);
    _amountY.text = s(e['amount_y']);
    final cat = s(e['category']);
    _cat = cat.isEmpty ? _cat : cat;
    _was
      ..['title'] = _title.text.trim()
      ..['description'] = _desc.text.trim()
      ..['price'] = _price.text.trim()
      ..['discount_type'] = _type
      ..['discount_percent'] = _percent.text.trim()
      ..['discount_amount'] = _discountAmount.text.trim()
      ..['buy_x'] = _buyX.text.trim()
      ..['get_y'] = _getY.text.trim()
      ..['spend_x'] = _spendX.text.trim()
      ..['amount_y'] = _amountY.text.trim()
      ..['category'] = _cat;
  }

  /// The body for an edit: the id, then only what the viewer changed.
  Map<String, dynamic> _editBody() {
    final body = <String, dynamic>{'id': widget.postId};
    void put(String key, String now) {
      if (now != (_was[key] ?? '')) body[key] = now;
    }

    put('title', _title.text.trim());
    put('description', _desc.text.trim());
    put('price', _price.text.trim());
    put('category', _cat);
    put('discount_type', _type);
    put('discount_percent', _type == 'discount_percent' ? _percent.text.trim() : '');
    put('discount_amount', _type == 'discount_amount' ? _discountAmount.text.trim() : '');
    put('buy_x', _type == 'buy_get_discount' ? _buyX.text.trim() : '');
    put('get_y', _type == 'buy_get_discount' ? _getY.text.trim() : '');
    put('spend_x', _type == 'spend_get_off' ? _spendX.text.trim() : '');
    put('amount_y', _type == 'spend_get_off' ? _amountY.text.trim() : '');
    if (_end != null) body['end_date'] = DateFormat('yyyy-MM-dd 00:00:00').format(_end!);
    return body;
  }

  @override
  void dispose() {
    for (final c in [_title, _desc, _percent, _discountAmount, _buyX, _getY, _spendX, _amountY, _price]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickPhoto() async {
    if (_photos.length >= 10) return;
    final seam = OfferWriteScreen.photoUploader;
    if (seam != null) {
      final src = await seam();
      if (src != null && mounted) setState(() => _photos.add(src));
      return;
    }
    if (_fxPhoto.isNotEmpty) return setState(() => _photos.add('$_fxPhoto${_photos.length}'));
    final x = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (x == null || !mounted) return;
    final src = await uploadImage(context: context, file: x, handle: 'x-image', multiple: false, setUploadingState: (v) {
      if (mounted) setState(() => _uploading = v);
    });
    if (src != null && mounted) setState(() => _photos.add(src));
  }

  Future<void> _pickEnd() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _end ?? now.add(const Duration(days: 7)),
      firstDate: now.add(const Duration(days: 1)),
      lastDate: now.add(const Duration(days: 365 * 3)),
    );
    if (picked != null && mounted) setState(() => _end = picked);
  }

  String? _whyNot() {
    if (_cat.isEmpty) return tr('Choose a category');
    if (_title.text.trim().length < 3 || _title.text.trim().length > 100) {
      return tr('The title has to be between 3 and 100 characters');
    }
    if (_desc.text.trim().length < 32 || _desc.text.trim().length > 1000) {
      return tr('The description has to be between 32 and 1000 characters');
    }
    /* an edit never touches the pictures: the site keeps the ones it already has */
    if (!_editing && _photos.isEmpty) return tr('Add at least one picture');
    if (_type == 'discount_percent') {
      final p = int.tryParse(_percent.text.trim());
      if (p == null || p < 1 || p > 99) return tr('The discount percentage has to be between 1 and 99');
    }
    if (_type == 'discount_amount' && _discountAmount.text.trim().isEmpty) return tr('Write the discount amount');
    if (_type == 'buy_get_discount' && (_buyX.text.trim().isEmpty || _getY.text.trim().isEmpty)) {
      return tr('Write how many he buys and how many he gets');
    }
    if (_type == 'spend_get_off' && (_spendX.text.trim().isEmpty || _amountY.text.trim().isEmpty)) {
      return tr('Write the spend and the amount taken off');
    }
    if (_end != null && !_end!.isAfter(DateTime.now())) return tr('The end date has to be after today');
    return null;
  }

  String _refusal(String said) {
    if (said.contains('offers_enabled')) return tr('Offers are closed on this site right now.');
    if (said.contains('can_create_offers')) return tr('Your account cannot create offers on this site.');
    if (said.contains('paid_offers_enabled')) return tr('Offers here are paid from the wallet, which this app does not do.');
    return said.isEmpty ? tr('Could not publish') : said;
  }

  Future<void> _submit() async {
    if (_busy || _uploading) return;
    final why = _whyNot();
    if (why != null) return setState(() => _error = why);
    if (_editing) return _saveEdit();
    setState(() {
      _busy = true;
      _error = null;
    });
    String? error;
    try {
      final r = await offerPublishApi({
        'category': _cat,
        'title': _title.text.trim(),
        'discount_type': _type,
        'discount_percent': _type == 'discount_percent' ? _percent.text.trim() : '',
        'discount_amount': _type == 'discount_amount' ? _discountAmount.text.trim() : '',
        'buy_x': _type == 'buy_get_discount' ? _buyX.text.trim() : '',
        'get_y': _type == 'buy_get_discount' ? _getY.text.trim() : '',
        'spend_x': _type == 'spend_get_off' ? _spendX.text.trim() : '',
        'amount_y': _type == 'spend_get_off' ? _amountY.text.trim() : '',
        'end_date': _end == null ? '' : DateFormat('yyyy-MM-dd 00:00:00').format(_end!),
        'price': _price.text.trim(),
        'description': _desc.text.trim(),
        'photos': [for (final p in _photos) {'source': p}],
      });
      if (r['statusCode'] != 200) {
        final b = r['body'];
        error = _refusal((b is Map ? (b['message'] ?? b['error']) : null)?.toString() ?? '');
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

  /// The edit: the site keeps whatever the app leaves out, so only the changed fields go.
  Future<void> _saveEdit() async {
    final body = _editBody();
    if (body.length == 1) return setState(() => _error = tr('Nothing changed'));
    setState(() {
      _busy = true;
      _error = null;
    });
    String? error;
    try {
      final r = await offerEditApi(body);
      if (r['statusCode'] != 200) {
        final b = r['body'];
        error = _refusal((b is Map ? (b['message'] ?? b['error']) : null)?.toString() ?? '');
      }
    } catch (_) {
      error = tr('Could not save');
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

  Widget _tf(String key, TextEditingController c, String label, {TextInputType? type, int lines = 1, int? maxLength}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextField(
          key: ValueKey(key),
          controller: c,
          keyboardType: type,
          minLines: lines,
          maxLines: lines,
          maxLength: maxLength,
          decoration: InputDecoration(labelText: tr(label), border: const OutlineInputBorder()),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr(_editing ? 'Edit offer' : 'Create an offer'))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        DropdownButtonFormField<String>(
          key: const ValueKey('ow-category'),
          initialValue: _cat.isEmpty ? null : _cat,
          isExpanded: true,
          decoration: InputDecoration(labelText: tr('Category'), border: const OutlineInputBorder()),
          items: [
            for (final c in _cats) DropdownMenuItem(value: c.$1, child: Text(c.$2)),
          ],
          onChanged: (v) => setState(() => _cat = v ?? ''),
        ),
        const SizedBox(height: 10),
        _tf('ow-title', _title, 'Offer title', maxLength: 100),
        DropdownButtonFormField<String>(
          key: const ValueKey('ow-type'),
          initialValue: _type,
          isExpanded: true,
          decoration: InputDecoration(labelText: tr('Discount type'), border: const OutlineInputBorder()),
          items: [for (final e in _types.entries) DropdownMenuItem(value: e.key, child: Text(tr(e.value)))],
          onChanged: (v) => setState(() => _type = v ?? 'discount_percent'),
        ),
        const SizedBox(height: 10),
        if (_type == 'discount_percent')
          _tf('ow-percent', _percent, 'Discount percent (1-99)', type: TextInputType.number),
        if (_type == 'discount_amount')
          _tf('ow-discount-amount', _discountAmount, 'Discount amount', type: const TextInputType.numberWithOptions(decimal: true)),
        if (_type == 'buy_get_discount') ...[
          _tf('ow-buy-x', _buyX, 'He buys', type: TextInputType.number),
          _tf('ow-get-y', _getY, 'He gets', type: TextInputType.number),
        ],
        if (_type == 'spend_get_off') ...[
          _tf('ow-spend-x', _spendX, 'He spends', type: const TextInputType.numberWithOptions(decimal: true)),
          _tf('ow-amount-y', _amountY, 'Taken off', type: const TextInputType.numberWithOptions(decimal: true)),
        ],
        _tf('ow-price', _price, 'Price', type: const TextInputType.numberWithOptions(decimal: true)),
        _tf('ow-desc', _desc, 'Description', lines: 4, maxLength: 1000),
        Row(children: [
          Expanded(
            child: OutlinedButton.icon(
              key: const ValueKey('ow-end'),
              onPressed: _pickEnd,
              icon: const Icon(Icons.event_outlined),
              label: Text(_end == null ? tr('End date (optional)') : DateFormat('yyyy-MM-dd').format(_end!)),
            ),
          ),
        ]),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          key: const ValueKey('ow-photo'),
          onPressed: (_uploading || _photos.length >= 10) ? null : _pickPhoto,
          icon: _uploading
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.photo),
          label: Text(_photos.isEmpty ? tr('Add a picture') : '${tr('Pictures')}: ${_photos.length}/10'),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(_error!, key: const ValueKey('ow-error'), style: const TextStyle(color: Colors.red)),
          ),
        const SizedBox(height: 16),
        FilledButton(
          key: const ValueKey('ow-submit'),
          onPressed: (_busy || _uploading) ? null : _submit,
          child: _busy
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : Text(tr(_editing ? 'Save' : 'Publish')),
        ),
      ]),
    );
  }
}
