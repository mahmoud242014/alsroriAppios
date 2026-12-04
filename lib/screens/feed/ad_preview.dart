import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../common/config.dart';
import '../../utilities/functions.dart';

/// An address the site sent, or a path it stored after an upload (files/2026/11/x.jpg).
String adMediaUrl(String s) {
  final v = s.trim();
  if (v.isEmpty) return '';
  if (v.startsWith('http://') || v.startsWith('https://')) return v;
  return '$apiURL/content/uploads/${v.startsWith('/') ? v.substring(1) : v}';
}

String _first(Map m, List<String> keys) {
  for (final k in keys) {
    final v = m[k];
    if (v is String && v.trim().isNotEmpty) return v;
  }
  return '';
}

/// The resized `<key>_thumb` the site sends next to a field when there is one, else the field.
String _pref(Map m, String k) {
  final t = m['${k}_thumb'];
  if (t is String && t.trim().isNotEmpty) return t;
  final v = m[k];
  return v is String ? v : '';
}

bool adPostIsVideo(Map p) => isTrue(p['has_video']) || p['media_type'] == 'video' || p['media_type'] == 'reel' || p['video'] is Map;

/// The picture for one of the viewer's posts (feed/ads/my_posts): a video or reel shows its
/// thumbnail, a photo post its photo, each preferring the site's resized copy.
String adPostThumb(Map p) {
  var s = '';
  if (adPostIsVideo(p)) s = _pref(p, 'thumbnail');
  if (s.trim().isEmpty) s = _pref(p, 'photo');
  if (s.trim().isEmpty) s = _pref(p, 'thumbnail');
  if (s.trim().isEmpty) s = _first(p, const ['thumb', 'source', 'picture', 'image', 'post_image']);
  if (s.isEmpty && p['photos'] is List && (p['photos'] as List).isNotEmpty) {
    final f = (p['photos'] as List).first;
    if (f is Map) s = _first(f, const ['source', 'photo', 'thumbnail']);
    if (f is String) s = f;
  }
  return adMediaUrl(s);
}

/// "2026-12-04 15:30" in local time from the site's UTC string; the raw text if it will not parse.
String adPostTime(Map p) {
  final raw = '${p['time'] ?? p['post_time'] ?? ''}'.trim();
  if (raw.isEmpty) return '';
  try {
    final d = convertedTime(raw);
    String two(int n) => n.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
  } catch (_) {
    return raw;
  }
}

String adPostText(Map p) => decodeHtmlEntities('${p['text'] ?? ''}').trim();
String adPostAuthor(Map p) => decodeHtmlEntities(_first(p, const ['author_name', 'user_fullname', 'post_author_name', 'user_name', 'name']));

Widget _img(String url, {double? height, BoxFit fit = BoxFit.cover}) => Image.network(
      url,
      height: height,
      width: double.infinity,
      fit: fit,
      cacheWidth: 1080,
      loadingBuilder: (_, child, p) => p == null ? child : Container(height: height, color: const Color(0x11000000)),
      errorBuilder: (_, __, ___) => Container(height: height, color: const Color(0x11000000), alignment: Alignment.center, child: const Icon(Icons.image_not_supported_outlined)),
    );

/// A post shown the way the feed shows it: author, text, then the picture or video poster.
class AdPostCard extends StatelessWidget {
  final Map post;
  final bool selected;
  final VoidCallback? onTap;
  const AdPostCard({super.key, required this.post, this.selected = false, this.onTap});

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final author = adPostAuthor(post);
    final pic = adMediaUrl(_pref(post, 'author_picture').isNotEmpty ? _pref(post, 'author_picture') : _first(post, const ['user_picture', 'post_author_picture']));
    final text = adPostText(post);
    final thumb = adPostThumb(post);
    final video = adPostIsVideo(post);
    final photo = isTrue(post['has_photo']);
    final when = adPostTime(post);
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: selected ? th.colorScheme.primary : th.dividerColor, width: selected ? 2 : 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (author.isNotEmpty || pic.isNotEmpty)
            ListTile(
              dense: true,
              leading: CircleAvatar(radius: 18, backgroundImage: pic.isEmpty ? null : NetworkImage(pic), onBackgroundImageError: pic.isEmpty ? null : (_, __) {}, child: pic.isEmpty ? const Icon(Icons.person, size: 18) : null),
              title: Text(author, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: when.isEmpty ? null : Text(when, maxLines: 1, overflow: TextOverflow.ellipsis),
              trailing: selected ? Icon(Icons.check_circle, color: th.colorScheme.primary) : null,
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
            child: Text(
              text.isNotEmpty ? text : (video ? tr('Video post') : photo ? tr('Photo post') : tr('Post')),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: text.isEmpty ? const TextStyle(fontStyle: FontStyle.italic) : null,
            ),
          ),
          if (thumb.isNotEmpty || video || photo)
            Stack(alignment: Alignment.center, children: [
              thumb.isNotEmpty
                  ? _img(thumb, height: 170)
                  : Container(height: 120, width: double.infinity, color: const Color(0x11000000), child: Icon(video ? Icons.videocam_outlined : Icons.photo_outlined, size: 36)),
              if (video) const CircleAvatar(backgroundColor: Colors.black54, child: Icon(Icons.play_arrow, color: Colors.white)),
            ]),
          if (author.isEmpty && pic.isEmpty && selected)
            Padding(padding: const EdgeInsets.all(8), child: Icon(Icons.check_circle, color: th.colorScheme.primary)),
        ]),
      ),
    );
  }
}

/// Everything the preview shows; the form fills it in from its own fields.
class AdPreviewData {
  final String title, description, image, video, placement, targetLabel, audience, budget, bidding, dates, notice;
  final bool isPost, edit;
  final Map? post;
  const AdPreviewData({
    required this.title,
    required this.description,
    required this.image,
    required this.video,
    required this.placement,
    required this.targetLabel,
    required this.audience,
    required this.budget,
    required this.bidding,
    required this.dates,
    required this.notice,
    required this.isPost,
    required this.edit,
    this.post,
  });
}

/// The last step before the create call: how the ad will look and its settings.
/// Pops true only when the Create (or Save) button is pressed.
class AdPreviewScreen extends StatelessWidget {
  final AdPreviewData d;
  const AdPreviewScreen({super.key, required this.d});

  Widget _row(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 110, child: Text(k, style: const TextStyle(fontWeight: FontWeight.w600))),
          Expanded(child: Text(v)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final img = adMediaUrl(d.image);
    return Scaffold(
      key: const ValueKey('ad-confirm'),
      appBar: AppBar(title: Text(d.edit ? tr('Review changes') : tr('Preview your ad'))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Text(tr('This is how your ad will look'), style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 8),
        if (d.isPost && d.post != null)
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(tr('Sponsored'), style: const TextStyle(fontWeight: FontWeight.w700))),
            AdPostCard(key: const ValueKey('ad-preview-post'), post: d.post!),
          ])
        else
          Card(
            key: const ValueKey('ad-preview-card'),
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: Theme.of(context).dividerColor)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(padding: const EdgeInsets.fromLTRB(12, 10, 12, 6), child: Text(tr('Sponsored'), style: Theme.of(context).textTheme.bodySmall)),
              if (d.title.isNotEmpty) Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Text(d.title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
              if (d.description.isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(12, 4, 12, 8), child: Text(d.description)),
              if (img.isNotEmpty)
                _img(img, height: 190)
              else if (d.video.isNotEmpty)
                Container(key: const ValueKey('ad-preview-video'), height: 150, width: double.infinity, color: Colors.black87, child: const Icon(Icons.play_circle_outline, color: Colors.white, size: 48)),
              if (img.isNotEmpty && d.video.isNotEmpty)
                Padding(padding: const EdgeInsets.all(8), child: Row(children: [const Icon(Icons.videocam_outlined, size: 18), const SizedBox(width: 6), Text(tr('Video added'))])),
            ]),
          ),
        if (d.isPost && (d.title.isNotEmpty || d.description.isNotEmpty))
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 4),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (d.title.isNotEmpty) Text(d.title, style: const TextStyle(fontWeight: FontWeight.w700)),
              if (d.description.isNotEmpty) Text(d.description),
            ]),
          ),
        const SizedBox(height: 12),
        _row(tr('Target'), d.targetLabel),
        _row(tr('Where to show'), d.placement),
        _row(tr('Audience'), d.audience),
        _row(tr('Budget'), d.budget),
        _row(tr('Pay per'), d.bidding),
        _row(tr('Dates'), d.dates),
        const SizedBox(height: 12),
        Text(d.notice, key: const ValueKey('ad-preview-notice')),
        const SizedBox(height: 80),
      ]),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            Expanded(child: OutlinedButton(key: const ValueKey('ad-confirm-no'), onPressed: () => Navigator.pop(context, false), child: Text(tr('Back to edit')))),
            const SizedBox(width: 12),
            Expanded(child: FilledButton(key: const ValueKey('ad-confirm-yes'), onPressed: () => Navigator.pop(context, true), child: Text(d.edit ? tr('Save') : tr('Create')))),
          ]),
        ),
      ),
    );
  }
}
