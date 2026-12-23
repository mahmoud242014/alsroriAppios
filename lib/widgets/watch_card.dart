import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../utilities/functions.dart' show decodeHtmlEntities;
import 'post_engagement.dart' show pickVideoSource, postMedia;

/// One row of the Watch list: the video's own picture across the card, a play button in the
/// middle and the length in the corner, then the caption in two lines at most.
///
/// The picture and the length both come from the post the site sent: the picture is the media
/// thumbnail, and the length is read off the video file itself, because the site sends no length
/// per post. A post whose length could not be read shows no badge rather than a made-up number.
class WatchCard extends StatefulWidget {
  final Map<String, dynamic> post;
  final VoidCallback? onTap;

  const WatchCard({super.key, required this.post, this.onTap});

  /// Test seam: how the picture is drawn. Null keeps the network image.
  @visibleForTesting
  static Widget Function(String url)? debugThumbBuilder;

  /// Test seam: reads a video's length as `m:ss`. Null when it could not be read.
  @visibleForTesting
  static Future<String?> Function(String url) durationReader = _readDuration;

  static final Map<String, String?> _durationCache = {};

  static Future<String?> _readDuration(String url) async {
    final c = VideoPlayerController.networkUrl(Uri.parse(url));
    try {
      await c.initialize();
      final d = c.value.duration;
      if (d <= Duration.zero) return null;
      return '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';
    } catch (_) {
      return null;
    } finally {
      try {
        await c.dispose();
      } catch (_) {}
    }
  }

  @override
  State<WatchCard> createState() => _WatchCardState();
}

class _WatchCardState extends State<WatchCard> {
  String? _length;

  /// The length the post itself carries, in the video object (`video_duration`, seconds). Null
  /// when the site did not send one, which is when the file is read instead.
  int? _postedSeconds() {
    for (final key in const ['video', 'reel']) {
      final m = widget.post[key];
      if (m is! Map) continue;
      final raw = m['video_duration'];
      final n = raw is int ? raw : int.tryParse('${raw ?? ''}'.trim());
      if (n != null && n > 0) return n;
    }
    return null;
  }

  static String _clock(int seconds) =>
      '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';

  String _s(dynamic v) => v == null ? '' : decodeHtmlEntities(v.toString());

  Map? get _media => postMedia(widget.post);

  String get _videoUrl => pickVideoSource(_media) ?? '';

  String get _thumb => _s(_media?['thumbnail']).trim();

  @override
  void initState() {
    super.initState();
    /* the post's own length first: no download, no wait. The file is only read when it is absent. */
    final posted = _postedSeconds();
    if (posted != null) {
      _length = _clock(posted);
      return;
    }
    _readLength();
  }

  Future<void> _readLength() async {
    final url = _videoUrl;
    if (url.isEmpty) return;
    if (WatchCard._durationCache.containsKey(url)) {
      final cached = WatchCard._durationCache[url];
      if (cached != null && mounted) setState(() => _length = cached);
      return;
    }
    final read = await WatchCard.durationReader(url);
    WatchCard._durationCache[url] = read;
    if (read != null && mounted) setState(() => _length = read);
  }

  String _count(dynamic raw) {
    final n = int.tryParse('${raw ?? ''}'.trim());
    if (n == null) return _s(raw).trim();
    if (n < 1000) return '$n';
    final k = n / 1000;
    return k >= 100 ? '${k.round()}K' : '${k.toStringAsFixed(1)}K';
  }

  /// `views · comments · reviews`, in one line, in the reader's own direction. Nothing else sits
  /// on that line: a lone number off to the side was a stray reaction count, not part of it.
  String _stats() {
    final post = widget.post;
    final parts = <String>[];
    final views = _count(post['views_formatted'] ?? post['views']);
    if (views.isNotEmpty && views != '0') parts.add('$views ${tr('views')}');
    final comments = _count(post['comments']);
    if (comments.isNotEmpty) parts.add('$comments ${tr('comments')}');
    final rating = '${post['rating'] ?? ''}'.trim();
    if (rating.isNotEmpty && rating != '0') parts.add('$rating ${tr('reviews')}');
    return parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final post = widget.post;
    final text = _s(post['text_plain']).trim();
    final author = _s(post['post_author_name']).trim();
    final avatar = _s(post['post_author_picture']).trim();
    final stats = _stats();

    return InkWell(
      onTap: widget.onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(0, 10, 0, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(children: [
              CircleAvatar(
                radius: 18,
                backgroundColor: theme.colorScheme.primary.withValues(alpha: 0.12),
                backgroundImage: avatar.isEmpty ? null : CachedNetworkImageProvider(avatar, maxWidth: 96),
                child: avatar.isEmpty
                    ? Text(author.isEmpty ? '?' : author.substring(0, 1),
                        style: theme.textTheme.titleSmall)
                    : null,
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  author,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              if (post['post_author_verified'] == true || post['post_author_verified'] == 1) ...[
                const SizedBox(width: 4),
                Icon(Icons.verified, size: 16, color: theme.colorScheme.primary),
              ],
            ]),
          ),
          AspectRatio(
            aspectRatio: 16 / 9,
            child: Stack(fit: StackFit.expand, children: [
              Container(color: Colors.black),
              if (_thumb.isNotEmpty)
                WatchCard.debugThumbBuilder?.call(_thumb) ??
                    CachedNetworkImage(
                      imageUrl: _thumb,
                      fit: BoxFit.cover,
                      memCacheWidth: 1080,
                      errorWidget: (_, __, ___) => const SizedBox.shrink(),
                    ),
              Center(
                child: Container(
                  width: 62,
                  height: 62,
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.55),
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white70, width: 1.5),
                  ),
                  child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 40),
                ),
              ),
              if ((_length ?? '').isNotEmpty)
                PositionedDirectional(
                  bottom: 8,
                  start: 8,
                  child: Container(
                    key: const ValueKey('watch_length'),
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.72),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      _length!,
                      textDirection: ui.TextDirection.ltr,
                      style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
            ]),
          ),
          if (text.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              child: Text(
                text,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.start,
                style: theme.textTheme.bodyMedium,
              ),
            ),
          if (stats.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: Text(
                stats,
                textAlign: TextAlign.start,
                style: theme.textTheme.bodySmall?.copyWith(color: theme.hintColor),
              ),
            ),
        ]),
      ),
    );
  }
}
