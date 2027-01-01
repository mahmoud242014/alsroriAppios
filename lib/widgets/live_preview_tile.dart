import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../utilities/live_api.dart';
import '../utilities/live_engine.dart';

/// The reels' live tile: the room's own picture, not a still of it.
///
/// The owner's rule is that a broadcast looks like a reel with the video already running, and his
/// other rule is that the free Agora account is not spent on previews: **one watching connection at
/// a time, for the tile the person is actually on**. So this tile joins only while [active], leaves
/// the moment it is not, and leaves again when the app goes to the background. Every other tile is
/// the cover photo with the live badge.
class LivePreviewTile extends StatefulWidget {
  const LivePreviewTile({super.key, required this.postId, this.cover = '', this.active = true});

  final String postId;
  final String cover;

  /// True while this tile is the one on screen. A tile that is not on screen holds no connection.
  final bool active;

  @override
  State<LivePreviewTile> createState() => _LivePreviewTileState();
}

class _LivePreviewTileState extends State<LivePreviewTile> with WidgetsBindingObserver {
  LiveEngine? _engine;
  bool _joining = false;
  bool _gaveUp = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.active) _join();
  }

  @override
  void didUpdateWidget(covariant LivePreviewTile old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) {
      _join();
    } else if (!widget.active && old.active) {
      _leave();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    /* a phone that goes to the background is a phone that is not watching */
    if (state == AppLifecycleState.paused || state == AppLifecycleState.inactive) {
      _leave();
    } else if (state == AppLifecycleState.resumed && widget.active) {
      _join();
    }
  }

  Future<void> _join() async {
    if (_joining || _engine != null || _gaveUp) return;
    _joining = true;
    try {
      final c = await LiveApi.join(widget.postId);
      final e = await createLiveEngine();
      await e.join(credentials: c, host: false);
      await e.setMuted(true);
      if (!mounted || !widget.active) {
        await e.leave();
        return;
      }
      setState(() => _engine = e);
    } catch (_) {
      /* the cover photo is the tile's own answer when the room will not open */
      if (mounted) setState(() => _gaveUp = true);
    } finally {
      _joining = false;
    }
  }

  Future<void> _leave() async {
    final e = _engine;
    _engine = null;
    if (mounted) setState(() {});
    await e?.leave();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    final e = _engine;
    _engine = null;
    e?.leave();
    super.dispose();
  }

  Widget get _still => widget.cover.isEmpty
      ? const ColoredBox(color: Colors.black)
      : CachedNetworkImage(
          imageUrl: widget.cover,
          fit: BoxFit.cover,
          errorWidget: (_, __, ___) => const ColoredBox(color: Colors.black),
        );

  @override
  Widget build(BuildContext context) {
    final e = _engine;
    final view = e == null || _gaveUp ? null : e.remoteView(key: const ValueKey('reel_live_preview'));
    if (view == null) return _still;
    return ClipRect(child: SizedBox.expand(child: FittedBox(fit: BoxFit.cover, child: view)));
  }
}
