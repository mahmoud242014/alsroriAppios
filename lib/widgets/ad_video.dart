import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

/// Muted looping video for a sponsored full-screen page (Reels pager, Stories viewer).
/// Display only: no view or click is reported (billing stays off).
/// Plays only while [active] and the app is in the foreground; any failure leaves
/// the widget empty so the poster/image below stays visible.
class AdVideo extends StatefulWidget {
  final String url;
  final bool active;

  /// Called once after the first load AND one retry both fail (or the init
  /// times out), so the parent can swap in a non-video fallback instead of
  /// leaving a silent black page.
  final void Function()? onFailed;

  /// Muted keeps the feed quiet while scrolling; the full-screen placements keep their sound.
  final bool muted;

  /// Test seam: how long initialize may take before it counts as failed.
  static Duration initTimeout = const Duration(seconds: 10);

  const AdVideo({super.key, required this.url, this.active = true, this.onFailed, this.muted = false});

  @override
  State<AdVideo> createState() => _AdVideoState();
}

class _AdVideoState extends State<AdVideo> with WidgetsBindingObserver {
  VideoPlayerController? _c;
  bool _ready = false;
  bool _foreground = true;
  int _attempts = 0;

  bool get _on => widget.active && _foreground;


  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _init();
  }

  /* onFailed must never fire synchronously: initState runs during the parent's
     build, and the parent setStates on it (swap in the fallback) */
  void _notifyFailed() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onFailed?.call();
    });
  }

  Future<void> _init() async {
    final uri = Uri.tryParse(widget.url);
    if (uri == null || !(uri.scheme == 'http' || uri.scheme == 'https')) {
      _notifyFailed();
      return;
    }
    _attempts++;
    final c = VideoPlayerController.networkUrl(uri);
    _c = c;
    try {
      await c.initialize().timeout(AdVideo.initTimeout);
      if (!mounted || _c != c) {
        if (_c != c) await c.dispose();
        return;
      }
      await c.setLooping(true);
      await c.setVolume(widget.muted ? 0 : 1); /* the user asked for ad sound (voice note Dec 3); the feed card stays muted */
      if (!mounted || _c != c) return;
      setState(() => _ready = true);
      if (_on) await c.play();
    } catch (_) {
      /* one retry, then the parent swaps in its fallback (M46: a stalled or
         failed init used to leave a silent black page) */
      if (!mounted || _c != c) return;
      if (_attempts < 2) {
        /* never await dispose here: a stuck platform teardown must not block the retry */
        c.dispose().catchError((_) {});
        if (_c == c) _c = null;
        _init();
      } else {
        setState(() => _ready = false);
        _notifyFailed();
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _sync();
  }

  @override
  void didUpdateWidget(AdVideo old) {
    super.didUpdateWidget(old);
    /* the card's sound button flips this without rebuilding the player */
    if (old.muted != widget.muted) _c?.setVolume(widget.muted ? 0 : 1);
    if (widget.active != old.active) _sync();
  }

  void _sync() {
    final c = _c;
    if (c == null || !c.value.isInitialized) return;
    if (_on) {
      c.play();
    } else {
      c.pause();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    final c = _c;
    _c = null;
    c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    if (!_ready || c == null || !c.value.isInitialized) return const SizedBox.shrink();
    final size = c.value.size;
    return SizedBox.expand(
      child: FittedBox(
        fit: BoxFit.contain, /* show the full creative, letterboxed (voice note Dec 3) */
        clipBehavior: Clip.hardEdge,
        child: SizedBox(width: size.width <= 0 ? 1 : size.width, height: size.height <= 0 ? 1 : size.height, child: VideoPlayer(c)),
      ),
    );
  }
}
