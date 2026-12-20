import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;

/// One renderer for one participant. Do not share a texture or reshape one person's stream to fit
/// both tiles. The WebRTC renderer center-crops the original frame to the tile's own dimensions.
class LiveRtcVideo extends StatefulWidget {
  const LiveRtcVideo({super.key, required this.stream, required this.fallback, this.cover = true, this.mirror = false});

  final rtc.MediaStream stream;
  final Widget fallback;
  final bool cover;
  final bool mirror;

  @override
  State<LiveRtcVideo> createState() => _LiveRtcVideoState();
}

class _LiveRtcVideoState extends State<LiveRtcVideo> {
  final _renderer = rtc.RTCVideoRenderer();
  late final Future<void> _ready;
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    _renderer.onFirstFrameRendered = () { if (mounted) setState(() {}); };
    _ready = _initialize();
  }

  Future<void> _initialize() async {
    try {
      await _renderer.initialize();
      if (!mounted) return;
      _renderer.srcObject = widget.stream;
      setState(() => _initialized = true);
    } catch (_) { /* The participant photo remains visible until video renders. */ }
  }

  @override
  void didUpdateWidget(covariant LiveRtcVideo oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_initialized && oldWidget.stream != widget.stream) _renderer.srcObject = widget.stream;
  }

  @override
  Widget build(BuildContext context) {
    if (!_initialized) return widget.fallback;
    return Stack(fit: StackFit.expand, children: [
      widget.fallback,
      rtc.RTCVideoView(_renderer, mirror: widget.mirror,
        objectFit: widget.cover ? rtc.RTCVideoViewObjectFit.RTCVideoViewObjectFitCover
            : rtc.RTCVideoViewObjectFit.RTCVideoViewObjectFitContain,
        placeholderBuilder: (_) => const SizedBox.shrink()),
    ]);
  }

  @override
  void dispose() {
    _renderer.onFirstFrameRendered = null;
    _ready.whenComplete(_renderer.dispose).catchError((_) {});
    super.dispose();
  }
}
