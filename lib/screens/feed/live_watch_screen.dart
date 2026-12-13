import 'dart:async';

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

/// What the room's door says to this person. Three different things to look at, so three states.
enum LiveDoor { open, closed, pending, refused }

class _LiveWatchScreenState extends State<LiveWatchScreen> {
  LiveEngine? _engine;
  double? _aspect;
  String? _error;
  bool _joining = true;
  LiveDoor _door = LiveDoor.open;
  Timer? _gate;
  bool _asking = false;

  @override
  void initState() {
    super.initState();
    _open();
  }

  @override
  void dispose() {
    _gate?.cancel();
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

  /// The room's door first, the channel second: a closed room hands out no stream.
  Future<void> _open() async {
    try {
      final s = await LiveApi.room(widget.postId);
      if (!mounted) return;
      final closed = s.privacy == 'closed';
      final allowed = !closed ||
          s.access == 'host' ||
          s.access == 'accepted' ||
          s.access == 'invited';
      if (!allowed) {
        setState(() {
          _joining = false;
          _door = switch (s.access) {
            'pending' => LiveDoor.pending,
            'refused' => LiveDoor.refused,
            _ => LiveDoor.closed,
          };
        });
        /* the door opens by itself when the host accepts, the way the site's gate does */
        _gate?.cancel();
        _gate = Timer.periodic(const Duration(seconds: 5), (_) => _checkDoor());
        return;
      }
      /* an invitation is claimed before joining: that is what turns it into an entry */
      if (s.access == 'invited') {
        try {
          await LiveApi.acceptInvite(widget.postId);
        } catch (_) {/* the join below still decides: a refused entry is shown, not guessed */}
      }
      await _join();
    } on LiveRefused catch (e) {
      /* the site refused the room itself: show its words, and keep the reason in the log */
      debugPrint('live: room refused room=${widget.postId}: $e');
      if (mounted) {
        setState(() {
          _joining = false;
          _error = e.message.isNotEmpty ? e.message : tr('Could not join this live.');
        });
      }
    } catch (e, st) {
      /* the sentence stays in Arabic; the reason the room refused goes to the log, because a join
         that fails with no record is a join nobody can fix */
      debugPrint('live: could not join room=${widget.postId}: $e\n$st');
      if (mounted) {
        setState(() {
          _joining = false;
          _error = tr('Could not join this live.');
        });
      }
    }
  }

  Future<void> _checkDoor() async {
    if (!mounted) return;
    try {
      final s = await LiveApi.room(widget.postId);
      if (!mounted) return;
      final closed = s.privacy == 'closed';
      final allowed = !closed ||
          s.access == 'host' ||
          s.access == 'accepted' ||
          s.access == 'invited';
      if (allowed) {
        _gate?.cancel();
        setState(() => _joining = true);
        await _open();
        return;
      }
      final door = switch (s.access) {
        'pending' => LiveDoor.pending,
        'refused' => LiveDoor.refused,
        _ => LiveDoor.closed,
      };
      if (door != _door) setState(() => _door = door);
    } catch (_) {/* a failed check is not a closed door */}
  }

  Future<void> _askToEnter() async {
    if (_asking) return;
    setState(() => _asking = true);
    try {
      await LiveApi.requestAccess(widget.postId);
      if (mounted) setState(() => _door = LiveDoor.pending);
      _gate?.cancel();
      _gate = Timer.periodic(const Duration(seconds: 5), (_) => _checkDoor());
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..removeCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(tr('The request did not go through. Try again.'))));
      }
    } finally {
      if (mounted) setState(() => _asking = false);
    }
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
    } on LiveRefused catch (e) {
      debugPrint('live: join refused room=${widget.postId}: $e');
      if (mounted) {
        setState(() {
          _joining = false;
          _error = e.message.isNotEmpty ? e.message : tr('Could not join this live.');
        });
      }
    } catch (e, st) {
      /* the engine, not the site: a token that will not verify, an app id that does not match, a
         camera another app holds. The screen keeps one Arabic sentence; the reason goes to the log */
      debugPrint('live: engine join failed room=${widget.postId}: $e\n$st');
      if (mounted) {
        setState(() {
          _joining = false;
          _error = tr('Could not join this live.');
        });
      }
    }
  }

  /// Tries the room again from the top, which is what a refusal that was a stale state needs.
  void _retry() {
    setState(() {
      _error = null;
      _door = LiveDoor.open;
      _joining = true;
    });
    _open();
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
    if (_door != LiveDoor.open) {
      final (title, body) = switch (_door) {
        LiveDoor.pending => (
            tr('Your request is waiting for approval'),
            tr('The host will see it and decide. This screen opens by itself when they accept.')
          ),
        LiveDoor.refused => (
            tr('The host refused your request'),
            tr('You cannot enter this room.')
          ),
        _ => (tr('This room is closed'), tr('The host has to let you in.')),
      };
      return Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(_door == LiveDoor.refused ? Icons.lock_outline : Icons.lock,
                  key: const ValueKey('live_door_icon'),
                  size: 44,
                  color: Colors.white54),
              const SizedBox(height: 16),
              Text(title,
                  key: const ValueKey('live_door_title'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              Text(body,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white70, fontSize: 14, height: 1.4)),
              if (_door == LiveDoor.closed) ...[
                const SizedBox(height: 20),
                FilledButton(
                  key: const ValueKey('live_ask_to_enter'),
                  onPressed: _asking ? null : _askToEnter,
                  child: Text(tr('Ask to enter')),
                ),
              ],
            ]),
          ),
        ),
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
              FilledButton(
                key: const ValueKey('live_watch_retry'),
                onPressed: _retry,
                child: Text(tr('Retry')),
              ),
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
