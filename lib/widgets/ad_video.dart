import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

/// Muted looping video for a sponsored full-screen page (Reels pager, Stories viewer).
/// Display only: no view or click is reported (billing stays off).
/// Plays only while [active] and the app is in the foreground; any failure leaves
/// the widget empty so the poster/image below stays visible.
class AdVideo extends StatefulWidget {
  final String url;
  final bool active;
  const AdVideo({super.key, required this.url, this.active = true});

  @override
  State<AdVideo> createState() => _AdVideoState();
}

class _AdVideoState extends State<AdVideo> with WidgetsBindingObserver {
  VideoPlayerController? _c;
  bool _ready = false;
  bool _foreground = true;

  bool get _on => widget.active && _foreground;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _init();
  }

  Future<void> _init() async {
    final uri = Uri.tryParse(widget.url);
    if (uri == null || !(uri.scheme == 'http' || uri.scheme == 'https')) return;
    final c = VideoPlayerController.networkUrl(uri);
    _c = c;
    try {
      await c.initialize();
      if (!mounted || _c != c) {
        if (_c != c) await c.dispose();
        return;
      }
      await c.setLooping(true);
      await c.setVolume(0); /* ads never start with sound */
      if (!mounted || _c != c) return;
      setState(() => _ready = true);
      if (_on) await c.play();
    } catch (_) {
      /* no video: the image (if any) stays */
      if (mounted && _c == c) setState(() => _ready = false);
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
        fit: BoxFit.cover,
        clipBehavior: Clip.hardEdge,
        child: SizedBox(width: size.width <= 0 ? 1 : size.width, height: size.height <= 0 ? 1 : size.height, child: VideoPlayer(c)),
      ),
    );
  }
}
