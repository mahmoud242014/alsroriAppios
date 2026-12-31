import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../utilities/functions.dart';

/// Test seam: the photo picker+uploader, replaceable without a device.
Future<String?> Function(BuildContext context) reviewPhotoPicker = (ctx) async {
  final x = await ImagePicker().pickImage(source: ImageSource.gallery);
  if (x == null) return null;
  return uploadImage(context: ctx, file: x, handle: 'x-image', multiple: false, setUploadingState: (_) {});
};

/// Replaceable in tests. Reads and the one write of the review flow.
Future<Map<String, dynamic>> Function(String endpoint,
        {String method, Map<String, dynamic>? body, Map<String, dynamic>? query}) reviewApi =
    (endpoint, {method = 'GET', body, query}) =>
        sendAPIRequest(endpoint, method: method, body: body, queryParameters: query);

/// Reviewing a post, from the site's own routes:
///   GET  feed/reviews with node_type and node_id
///        -> enabled, is_author, can_review, replacement_enabled, reviews_count, rate, my_review
///   POST feed/review {node_type, node_id, rating "1".."5", review, photos:[{source}]}
/// The site decides whether a review is allowed: the sheet only shows the button when the site
/// says can_review and the viewer is not the author. Refusals are shown as the site's sentence.
/// Whether a sentence the site sent is Arabic, so an English refusal is never shown as-is
/// inside an Arabic sheet.
bool _isArabic(String text) => RegExp(r'[\u0600-\u06FF]').hasMatch(text);

class ReviewSheet extends StatefulWidget {
  final String nodeType;
  final String nodeId;
  final String nodeTitle;

  const ReviewSheet({
    super.key,
    required this.nodeId,
    this.nodeType = 'post',
    this.nodeTitle = '',
  });

  @override
  State<ReviewSheet> createState() => _ReviewSheetState();
}

class _ReviewSheetState extends State<ReviewSheet> {
  final _text = TextEditingController();
  Map<String, dynamic> _state = {};
  int _rating = 0;

  /// Photos attached to the review, the same shape the site takes: `photos: [{source}]`.
  final _photos = <String>[];
  bool _uploadingPhoto = false;

  /// The site's own limit is not documented in the route; four is what the sheet offers and the
  /// site refuses anything it does not want with its own sentence.
  static const int _maxPhotos = 4;
  bool _loading = true, _busy = false;
  String? _err, _done;

  bool get _enabled => isTrue(_state['enabled']);
  bool get _canReview => isTrue(_state['can_review']) && !isTrue(_state['is_author']);
  bool get _replaces => isTrue(_state['replacement_enabled']);
  Map get _mine => _state['my_review'] is Map ? _state['my_review'] as Map : const {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _err = null;
    });
    String? err;
    try {
      final r = await reviewApi('feed/reviews',
          query: {'node_type': widget.nodeType, 'node_id': widget.nodeId});
      final b = r['body'];
      if (r['statusCode'] == 200 && b is Map && b['data'] is Map) {
        _state = Map<String, dynamic>.from(b['data'] as Map);
        final mine = _mine['rating'];
        if (mine != null) _rating = int.tryParse('$mine') ?? 0;
        if (_mine['review'] != null && _text.text.isEmpty) {
          _text.text = '${_mine['review']}';
        }
        /* the review's own photos, when the site sends them back with it */
        final minePhotos = _mine['photos'];
        if (minePhotos is List && _photos.isEmpty) {
          for (final p in minePhotos) {
            final src = p is Map ? '${p['source'] ?? ''}'.trim() : '${p ?? ''}'.trim();
            if (src.isNotEmpty) _photos.add(src);
          }
        }
      } else if (r['statusCode'] == 403) {
        err = tr('Reviews are not available on this site yet.');
      } else {
        err = tr('Could not load the reviews. Try again later.');
      }
    } catch (_) {
      err = tr('Could not load the reviews. Try again later.');
    }
    if (!mounted) return;
    setState(() {
      _loading = false;
      _err = err;
    });
  }

  Future<void> _submit() async {
    if (_busy) return;
    if (_rating < 1) {
      setState(() => _err = tr('Please select a valid rate'));
      return;
    }
    if (_text.text.trim().length >= 1000) {
      setState(() => _err = tr('Your review must be less than 1000 characters'));
      return;
    }
    setState(() {
      _busy = true;
      _err = null;
      _done = null;
    });
    String? err;
    var done = false;
    try {
      final r = await reviewApi('feed/review', method: 'POST', body: {
        'node_type': widget.nodeType,
        'node_id': widget.nodeId,
        'rating': '$_rating',
        'review': _text.text.trim(),
        'photos': [for (final p in _photos) {'source': p}],
      });
      final b = r['body'];
      final c = r['statusCode'];
      if (c == 200 && b is Map && b['status'] == 'success') {
        if (b['data'] is Map) _state = Map<String, dynamic>.from(b['data'] as Map);
        done = true;
      } else if (c is int && c >= 400 && c < 500 && b is Map && b['message'] != null) {
        /* the site's own sentence when it is Arabic; the site answers in English for some
           refusals, and an English sentence inside an Arabic sheet is the defect itself */
        final said = '${b['message']}'.trim();
        err = _isArabic(said) ? said : tr('تعذر إتمام التقييم. حاول مرة أخرى.');
      } else {
        err = tr('Could not confirm the review. The status was re-read.');
        await _load();
      }
    } catch (_) {
      err = tr('Could not confirm the review. The status was re-read.');
      await _load();
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _err = err;
      _done = done ? tr('Your review was saved.') : null;
    });
  }

  Future<void> _addPhoto() async {
    if (_busy || _uploadingPhoto || _photos.length >= _maxPhotos) return;
    setState(() => _uploadingPhoto = true);
    String? src;
    try {
      src = await reviewPhotoPicker(context);
    } catch (_) {
      src = null;
    }
    if (!mounted) return;
    setState(() {
      _uploadingPhoto = false;
      if (src != null && src.isNotEmpty) _photos.add(src);
    });
  }

  Widget _photosRow() {
    return Row(
      key: const Key('review_photos'),
      children: [
        for (var i = 0; i < _photos.length; i++)
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 8),
            child: Stack(clipBehavior: Clip.none, children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.network(_photos[i], width: 48, height: 48, fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => const SizedBox(width: 48, height: 48)),
              ),
              PositionedDirectional(
                top: -6,
                end: -6,
                child: IconButton(
                  key: Key('review_photo_remove_$i'),
                  visualDensity: VisualDensity.compact,
                  iconSize: 16,
                  onPressed: _busy ? null : () => setState(() => _photos.removeAt(i)),
                  icon: const Icon(Icons.cancel),
                ),
              ),
            ]),
          ),
        if (_photos.length < _maxPhotos)
          TextButton.icon(
            key: const Key('review_add_photo'),
            onPressed: (_busy || _uploadingPhoto) ? null : _addPhoto,
            icon: _uploadingPhoto
                ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.add_photo_alternate_outlined, size: 18),
            label: Text(tr('Add a photo')),
          ),
      ],
    );
  }

  Widget _stars() {
    return Row(
      key: const Key('review_stars'),
      children: [
        for (var i = 1; i <= 5; i++)
          IconButton(
            key: Key('review_star_$i'),
            onPressed: _busy ? null : () => setState(() => _rating = i),
            icon: Icon(
              i <= _rating ? Icons.star_rounded : Icons.star_border_rounded,
              color: i <= _rating ? Colors.amber : null,
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final count = '${_state['reviews_count'] ?? 0}';
    final rate = '${_state['rate'] ?? ''}';
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.of(context).viewInsets.bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
            widget.nodeTitle.isEmpty ? tr('Review this post') : '${tr('Rate')} · ${widget.nodeTitle}',
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 8),
          if (_loading) const LinearProgressIndicator(),
          if (_err != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_err!, key: const Key('review_err'), style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ),
          if (_done != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_done!, key: const Key('review_done')),
            ),
          if (!_loading && _enabled) ...[
            Text('$count ${tr('reviews')}${rate.isEmpty ? '' : ' · $rate'}',
                key: const Key('review_summary'), style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
            /* the site's own empty state for the list, not a blank */
            if (count == '0')
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(tr('No reviews yet'), key: const Key('review_empty')),
              ),
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(tr('Post reviews'),
                  key: const Key('review_heading'),
                  style: const TextStyle(fontWeight: FontWeight.w600)),
            ),
            if (_canReview) ...[
              const SizedBox(height: 6),
              _stars(),
              TextField(
                key: const Key('review_text'),
                controller: _text,
                maxLines: 4,
                maxLength: 999,
                decoration: InputDecoration(
                  /* the site's own words, and its own placeholder */
                  labelText: tr('Write your review'),
                  hintText: tr('Say what you thought (optional)'),
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 4),
              _photosRow(),
              if (_replaces && _mine.isNotEmpty)
                Text(tr('Saving a new review replaces your earlier one.'),
                    style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 12)),
              const SizedBox(height: 8),
              FilledButton(
                key: const Key('review_submit'),
                onPressed: _busy ? null : _submit,
                /* replacement is on at the site: a second rating overwrites, so the action is an
                   edit when he already has one rather than a fresh rating */
                child: Text(_busy
                    ? tr('Saving...')
                    : (_mine.isNotEmpty ? tr('Edit review') : tr('Publish review'))),
              ),
            ] else
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  isTrue(_state['is_author'])
                      ? tr('لا يمكنك تقييم منشورك')
                      : tr('لقد قيّمت هذا المنشور سابقًا'),
                  key: const Key('review_blocked'),
                ),
              ),
          ],
          if (!_loading && !_enabled)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(tr('Reviews are not available right now.'), key: const Key('review_off')),
            ),
        ]),
      ),
    );
  }
}
