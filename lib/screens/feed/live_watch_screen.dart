import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../utilities/live_api.dart';
import '../../utilities/live_engine.dart';
import 'live_room_screen.dart';

/// Watching a live stream, natively.
///
/// It asks the site for this side's own room and token, joins the channel as a viewer, and hands
/// the picture to [LiveRoomScreen], which already draws the comments, the likes, the viewers and
/// the gifts. Nothing here is a web view: the stream is the app's own player, and the room around
/// it is the app's own screens.
class LiveWatchScreen extends StatefulWidget {
  final String postId;
  const LiveWatchScreen({super.key, required this.postId});

  @override
  State<LiveWatchScreen> createState() => _LiveWatchScreenState();
}

class _LiveWatchScreenState extends State<LiveWatchScreen> {
  LiveEngine? _engine;
  double? _aspect;
  String? _error;
  bool _joining = true;

  @override
  void initState() {
    super.initState();
    _join();
  }

  @override
  void dispose() {
    final e = _engine;
    _engine = null;
    if (e != null) {
      e.leave();
      e.dispose();
    }
    /* telling the site we left keeps the viewer count honest */
    LiveApi.leave(widget.postId).catchError((_) => false);
    super.dispose();
  }

  Future<void> _join() async {
    try {
      final c = await LiveApi.join(widget.postId);
      if (!mounted) return;
      if (!c.isUsable) {
        setState(() {
          _joining = false;
          _error = tr('This live is not ready yet.');
        });
        return;
      }
      final e = await createLiveEngine();
      await e.join(credentials: c, host: false);
      if (!mounted) {
        await e.dispose();
        return;
      }
      e.streamAspect.addListener(_onAspect);
      setState(() {
        _engine = e;
        _aspect = e.streamAspect.value;
        _joining = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _joining = false;
          _error = tr('Could not join this live.');
        });
      }
    }
  }

  void _onAspect() {
    final a = _engine?.streamAspect.value;
    if (mounted && a != _aspect) setState(() => _aspect = a);
  }

  @override
  Widget build(BuildContext context) {
    if (_joining) {
      return const Scaffold(
        backgroundColor: Colors.black,
        body: Center(child: CircularProgressIndicator()),
      );
    }
    final error = _error;
    if (error != null) {
      return Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(error,
                  key: const ValueKey('live_watch_error'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white)),
              const SizedBox(height: 16),
              TextButton(
                onPressed: () => Navigator.of(context).maybePop(),
                child: Text(tr('Close'), style: const TextStyle(color: Colors.white70)),
              ),
            ]),
          ),
        ),
      );
    }
    return LiveRoomScreen(
      postId: widget.postId,
      streamAspect: _aspect,
      videoBuilder: (room, ended) {
        final view = _engine?.remoteView(key: const ValueKey('live_stream'));
        if (view != null) return view;
        /* nobody publishing yet: the room's cover, never a black hole */
        if (room.cover.isNotEmpty) {
          return Image.network(room.cover, fit: BoxFit.cover);
        }
        return Container(
          color: Colors.black,
          alignment: Alignment.center,
          child: const Icon(Icons.live_tv, color: Colors.white24, size: 64),
        );
      },
    );
  }
}
