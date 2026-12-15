import 'dart:async';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import 'package:video_thumbnail/video_thumbnail.dart';
import 'package:visibility_detector/visibility_detector.dart';
import 'package:alsrori_app/utilities/feed_video_focus.dart';
import 'package:alsrori_app/utilities/functions.dart' show videoUri;

/// Facebook-style inline feed video: a muted, looping autoplay preview while the
/// post is mostly on screen (GIF-like), the poster behind it so the frame is
/// never a flat black box. A tap opens the full player with sound.
class FeedVideoPreview extends StatefulWidget {
  final String videoUrl;
  final String? posterUrl;
  final VoidCallback? onTap;

  const FeedVideoPreview({super.key, required this.videoUrl, this.posterUrl, this.onTap});

  /// Test seam: how long an initialize may take before it counts as failed.
  @visibleForTesting
  static Duration initTimeout = const Duration(seconds: 10);

  /// Test seam: how a missing poster is produced. The real one downloads the video and pulls a
  /// frame, so it is only run once the card is actually on screen (see _onVisibility).
  @visibleForTesting
  /// Test seam: how the poster is drawn. Null keeps the network/file image, so the app itself
  /// is unchanged; the store screenshots set it to hand in an offline picture.
  @visibleForTesting
  static Widget Function(String url)? debugPosterBuilder;

  static Future<String?> Function(String url) posterLoader = (url) =>
      VideoThumbnail.thumbnailFile(video: url, imageFormat: ImageFormat.JPEG, quality: 60);

  @override
  State<FeedVideoPreview> createState() => _FeedVideoPreviewState();
}

class _FeedVideoPreviewState extends State<FeedVideoPreview> {
  VideoPlayerController? _c;
  bool _ready = false;
  bool _failed = false;
  int _attempts = 0;
  String? _posterFile;
  static final Map<String, String?> _posterCache = {};
  static final Map<String, Future<String?>> _posterInflight = {};

  @override
  void initState() {
    super.initState();
    /* no poster work here: extracting a frame downloads the video, so it waits for the card to show */
    FeedVideoFocus.instance.focused.addListener(_onFocusChanged);
  }

  /// Only the card nearest the middle of the screen plays; this one starts when it takes its turn
  /// and pauses the moment another card does, instead of playing on behind it.
  void _onFocusChanged() {
    if (!mounted) return;
    if (FeedVideoFocus.instance.focused.value == this) {
      _start();
    } else {
      _c?.pause();
    }
  }

  Future<void> _loadPoster() async {
    if ((widget.posterUrl ?? '').isNotEmpty) return;
    if (_posterCache.containsKey(widget.videoUrl)) {
      _posterFile = _posterCache[widget.videoUrl];
      if (mounted) setState(() {});
      return;
    }
    /* one load per video even when the card scrolls out and back, or two cards share the video */
    final pending = _posterInflight[widget.videoUrl] ??= FeedVideoPreview.posterLoader(widget.videoUrl)
        .then<String?>((f) {
      _posterCache[widget.videoUrl] = f;
      return f;
    }).catchError((_) {
      _posterCache[widget.videoUrl] = null; /* no poster: the icon state stays, same as before */
      return null;
    }).whenComplete(() => _posterInflight.remove(widget.videoUrl));
    final file = await pending;
    if (!mounted) return;
    _posterFile = file;
    setState(() {});
  }

  Future<void> _start() async {
    if (_ready || _failed) {
      if (_ready) _c?.play();
      return;
    }
    if (_c != null) return; /* init in flight */
    _attempts++;
    final u = videoUri(widget.videoUrl);
    if (u == null) {
      /* no playable url: keep the poster and the tap-to-open, never a spinner */
      if (mounted) setState(() => _failed = true);
      return;
    }
    final c = VideoPlayerController.networkUrl(u);
    _c = c;
    try {
      await c.initialize().timeout(FeedVideoPreview.initTimeout);
      if (!mounted || _c != c) {
        if (_c != c) await c.dispose();
        return;
      }
      await c.setLooping(true);
      await c.setVolume(0); /* feed previews are muted by design */
      if (!mounted || _c != c) return;
      setState(() => _ready = true);
      if (FeedVideoFocus.instance.focused.value == this) await c.play();
    } catch (_) {
      if (!mounted || _c != c) return;
      if (_attempts < 2) {
        c.dispose().catchError((_) {}); /* never await: a stuck teardown must not block the retry */
        _c = null;
        if (FeedVideoFocus.instance.focused.value == this) _start();
      } else {
        c.dispose().catchError((_) {});
        _c = null;
        setState(() => _failed = true); /* poster + icon stay, a tap still opens the full player */
      }
    }
  }

  void _stop() {
    final c = _c;
    if (c == null) return;
    c.pause();
    c.dispose().catchError((_) {});
    _c = null;
    if (_ready && mounted) setState(() => _ready = false);
  }

  /// How far this card's middle is from the middle of the screen, so the card the user is actually
  /// looking at wins when two are partly on screen.
  double _centerDistance() {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return double.infinity;
    final centerY = box.localToGlobal(Offset(0, box.size.height / 2)).dy;
    final screen = MediaQuery.maybeOf(context)?.size.height ?? 0;
    if (screen <= 0) return centerY.abs();
    return (centerY - screen / 2).abs();
  }

  void _onVisibility(VisibilityInfo info) {
    if (info.visibleFraction > 0) _loadPoster();
    if (info.visibleFraction <= FeedVideoFocus.goneBelow) {
      /* fully off screen: free the player, the feed can hold many videos */
      FeedVideoFocus.instance.forget(this);
      _stop();
      return;
    }
    /* the card never plays on its own: the focus decides, and answers through _onFocusChanged */
    FeedVideoFocus.instance.report(this,
        fraction: info.visibleFraction, centerDistance: _centerDistance());
  }

  @override
  void dispose() {
    FeedVideoFocus.instance.focused.removeListener(_onFocusChanged);
    FeedVideoFocus.instance.forget(this);
    final c = _c;
    _c = null;
    c?.dispose().catchError((_) {});
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    return VisibilityDetector(
      key: Key('feed-video-vis-${widget.videoUrl}'),
      onVisibilityChanged: _onVisibility,
      child: InkWell(
        onTap: widget.onTap,
        child: Stack(fit: StackFit.expand, children: [
          Container(color: Colors.black),
          if (FeedVideoPreview.debugPosterBuilder != null)
            FeedVideoPreview.debugPosterBuilder!(widget.posterUrl ?? '')
          else if ((widget.posterUrl ?? '').isNotEmpty)
            CachedNetworkImage(imageUrl: widget.posterUrl!, memCacheWidth: 1080, fit: BoxFit.cover)
          else if (_posterFile != null)
            Image.file(File(_posterFile!), fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => const SizedBox.shrink()),
          if (_ready && c != null)
            Center(
              child: AspectRatio(
                aspectRatio: c.value.aspectRatio > 0 ? c.value.aspectRatio : 16 / 9,
                child: VideoPlayer(c),
              ),
            ),
          if (!_ready)
            const Center(child: Icon(Icons.play_circle_fill, color: Colors.white70, size: 56)),
          if (_ready)
            const Positioned(
              right: 8,
              bottom: 8,
              child: Icon(Icons.volume_off, color: Colors.white70, size: 18),
            ),
        ]),
      ),
    );
  }
}
