import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../utilities/live_api.dart';
import '../utilities/live_engine.dart';

/// The reels' live tile: the room's own picture, not a still of it.
///
/// The owner's rule is that a broadcast looks like a reel with the video already running. So the
/// tile joins the room as a viewer, muted (a preview must never take the sound from what the person
/// is watching), and draws the stream the room is sending. If the room refuses the join, or the
/// phone has no picture yet, the cover photo stands in, so the tile is never a black rectangle.
class LivePreviewTile extends StatefulWidget {
  const LivePreviewTile({super.key, required this.postId, this.cover = ''});

  final String postId;
  final String cover;

  @override
  State<LivePreviewTile> createState() => _LivePreviewTileState();
}

class _LivePreviewTileState extends State<LivePreviewTile> {
  LiveEngine? _engine;
  bool _gaveUp = false;

  @override
  void initState() {
    super.initState();
    _join();
  }

  Future<void> _join() async {
    try {
      final c = await LiveApi.join(widget.postId);
      final e = await createLiveEngine();
      await e.join(credentials: c, host: false);
      await e.setMuted(true);
      if (!mounted) {
        await e.leave();
        return;
      }
      setState(() => _engine = e);
    } catch (_) {
      /* the cover photo is the tile's own answer when the room will not open */
      if (mounted) setState(() => _gaveUp = true);
    }
  }

  @override
  void dispose() {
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
