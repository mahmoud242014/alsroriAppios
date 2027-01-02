import 'dart:async';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;

import '../../utilities/live_api.dart';
import '../../utilities/unshipped.dart';
import '../../utilities/live_engine.dart';
import '../../utilities/live_sfu_engine.dart';
import '../../utilities/live_rtc_viewer.dart';
import '../../widgets/live_rtc_video.dart';
import 'live_room_screen.dart';
import '../../utilities/functions.dart';

/// The ask: in as a viewer, or up on the stage as a guest, with a note the host reads.
class _AskToEnterSheet extends StatefulWidget {
  const _AskToEnterSheet();

  @override
  State<_AskToEnterSheet> createState() => _AskToEnterSheetState();
}

class _AskToEnterSheetState extends State<_AskToEnterSheet> {
  final _note = TextEditingController();
  String _mode = 'viewer';

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr('Ask to enter'),
                style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800)),
            const SizedBox(height: 12),
            Row(children: [
              for (final (key, label) in [('viewer', tr('Viewer')), ('guest', tr('Guest'))])
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 8),
                  child: GestureDetector(
                    key: ValueKey('live_ask_mode_$key'),
                    onTap: () => setState(() => _mode = key),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(999),
                        color: _mode == key ? const Color(0xFFFF2D6E) : Colors.transparent,
                        border: Border.all(color: Colors.white24),
                      ),
                      child: Text(label,
                          style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w700)),
                    ),
                  ),
                ),
            ]),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('live_ask_note'),
              controller: _note,
              maxLength: 200,
              maxLines: 3,
              minLines: 1,
              style: const TextStyle(color: Colors.white, fontSize: 13),
              decoration: InputDecoration(
                hintText: tr('A note for the host, if you like'),
                hintStyle: const TextStyle(color: Colors.white38, fontSize: 13),
                filled: true,
                fillColor: const Color(0xFF141922),
                counterStyle: const TextStyle(color: Colors.white38, fontSize: 11),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
              ),
            ),
            const SizedBox(height: 6),
            FilledButton(
              key: const ValueKey('live_ask_send'),
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFFFF2D6E), minimumSize: const Size.fromHeight(46)),
              onPressed: () => Navigator.of(context).pop((mode: _mode, note: _note.text)),
              child: Text(tr('Send the request'), style: const TextStyle(fontWeight: FontWeight.w800)),
            ),
          ]),
        ),
      ),
    );
  }
}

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

/// Keep the mesh route opt-in while native publishing and the browser/native device test are pending.
bool useLiveRtcWatch = const bool.fromEnvironment('ALSRORI_LIVE_WEBRTC_WATCH');
LiveRtcViewer Function(String postId) createLiveRtcViewer = LiveRtcViewer.new;

class _LiveWatchScreenState extends State<LiveWatchScreen> {
  LiveEngine? _engine;
  LiveRtcViewer? _rtcViewer;
  rtc.MediaStream? _guestCamera;
  bool _openingGuestCamera = false;
  /// True once this approval has had its camera attempt. Reset when the stage is taken away, so a
  /// second approval gets its own attempt.
  bool _autoCameraTried = false;
  double? _aspect;
  String? _error;
  bool _joining = true;
  LiveDoor _door = LiveDoor.open;
  Timer? _gate;
  /// On the SFU the guest's role comes from the room read: approval starts the publish and losing
  /// the stage stops it, without a socket in the media path.
  Timer? _stage;
  List<String> _diag = const [];
  bool _asking = false;

  /// How many people asked before this one, from the room's own queue block. Zero hides the line.
  int _ahead = 0;

  @override
  void initState() {
    super.initState();
    _open();
  }

  @override
  void dispose() {
    _gate?.cancel();
    _stage?.cancel();
    _rtcViewer?.dispose();
    final camera = _guestCamera;
    _guestCamera = null;
    if (camera != null) unawaited(_releaseGuestCamera(camera));
    _rtcViewer = null;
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
          _ahead = int.tryParse('${s.queue['ahead'] ?? 0}') ?? 0;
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
      await _join(s);
    } on LiveRefused catch (e) {
      /* the site refused the room itself: show its words, and keep the reason in the log */
      debugPrint('live: room refused room=${widget.postId}: $e');
      if (mounted) {
        setState(() {
          _joining = false;
          /* the site's own words when it has them, so the person knows whether the room is
             closed, the network is out, or something else refused; never a bare "failed" */
          _error = e.message.isNotEmpty ? e.message : tr('The site refused to open this live');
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

  /// The ask, in the site's own shape: a mode (in as a viewer or up on the stage as a guest) and an
  /// optional note the host reads.
  Future<void> _askToEnter() async {
    if (_asking) return;
    final answer = await showModalBottomSheet<({String mode, String note})>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _AskToEnterSheet(),
    );
    if (answer == null || !mounted) return;
    setState(() => _asking = true);
    try {
      await LiveApi.requestAccess(widget.postId, mode: answer.mode, note: answer.note);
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

  /// Taking the ask back, and going back to the room's door.
  Future<void> _cancelAsk() async {
    try {
      await LiveApi.cancelRequest(widget.postId);
    } catch (_) {/* the door below still shows the site's own state on the next check */}
    _gate?.cancel();
    if (!mounted) return;
    setState(() => _door = LiveDoor.closed);
  }

  Future<void> _joinRtc(LiveRoomState initial) async {
    final viewer = createLiveRtcViewer(widget.postId);
    viewer.seedGuestApproval(initial.acceptedGuest);
    _rtcViewer = viewer;
    try {
      await viewer.join();
      if (!mounted) return;
      viewer.addListener(_onRtcMedia);
      setState(() => _joining = false);
    } catch (_) {
      if (!mounted || _rtcViewer != viewer) return;
      _rtcViewer = null;
      viewer.dispose();
      setState(() {
        _joining = false;
        _error = tr('Could not join this live.');
      });
    }
  }

  void _onRtcMedia() {
    final camera = _guestCamera;
    if (camera != null && _rtcViewer?.publishing != true) {
      _guestCamera = null;
      unawaited(_releaseGuestCamera(camera));
    }
    final viewer = _rtcViewer;
    if (viewer != null) {
      if (!viewer.guestCanPublish) {
        /* off the stage: the next approval starts over */
        _autoCameraTried = false;
      } else if (!_autoCameraTried && _guestCamera == null && !_openingGuestCamera) {
        /* the site's own rule: an approved guest publishes without being asked twice. Waiting for
           the camera button left the guest on a black tile with the room thinking they were live. */
        _autoCameraTried = true;
        unawaited(_toggleGuestCamera());
      }
    }
    if (mounted) setState(() {});
  }

  Future<void> _releaseGuestCamera(rtc.MediaStream camera) async {
    for (final track in camera.getTracks()) {
      try { await track.stop(); } catch (_) {}
    }
    try { await camera.dispose(); } catch (_) {}
  }

  Future<void> _toggleGuestCamera() async {
    final viewer = _rtcViewer;
    if (viewer == null || !viewer.guestCanPublish || _openingGuestCamera) return;
    if (_guestCamera != null) {
      viewer.stopGuestCamera();
      return;
    }
    setState(() => _openingGuestCamera = true);
    try {
      final stream = await rtc.navigator.mediaDevices.getUserMedia({
        'audio': true, 'video': {'facingMode': 'user'},
      });
      if (!mounted || _rtcViewer != viewer || !viewer.publishGuestCamera(stream)) {
        await _releaseGuestCamera(stream);
        return;
      }
      _guestCamera = stream;
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('Could not open camera'))),
      );
    } finally {
      if (mounted) setState(() => _openingGuestCamera = false);
    }
  }

  Future<void> _join(LiveRoomState initial) async {
    if (useLiveRtcWatch) return _joinRtc(initial);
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
      /* the SFU carries the room's picture: who may publish is still the room's answer, read here
         on a slow clock instead of a socket */
      if (e is SfuLiveEngine) {
        e.diagnostics.addListener(_onDiag);
        e.waitingForHost.addListener(_onDiag);
        _diag = e.diagnostics.value;
        _stage?.cancel();
        _stage = Timer.periodic(const Duration(seconds: 4), (_) => _checkStage());
        unawaited(_checkStage());
      }
    } on LiveRefused catch (e) {
      debugPrint('live: join refused room=${widget.postId}: $e');
      if (mounted) {
        setState(() {
          _joining = false;
          /* the site's own code and HTTP status stay on the panel: on a phone there is no console,
             and "the site said no" without the code is a report nobody can act on */
          _diag = [
            'live refused code=${e.code} http=${e.httpStatus}',
            if (e.message.isNotEmpty) e.message,
          ];
          _error = e.message.isNotEmpty ? e.message : tr('Could not join this live.');
        });
      }
    } catch (e, st) {
      /* the engine, not the site: the SFU will not answer, a session will not open, a camera
         another app holds. The room falls back to peer-to-peer in the same place the engine is
         chosen, and only if that fails too does the person see a sentence */
      debugPrint('live: engine join failed room=${widget.postId}: $e\n$st');
      final engine = _engine;
      if (engine is SfuLiveEngine) {
        await engine.dispose();
        _engine = null;
        if (mounted) {
          setState(() {
            _diag = ['sfu join failed: $e'];
          });
          try {
            await _joinRtc(initial);
            return;
          } catch (e2) {
            debugPrint('live: p2p fallback failed room=${widget.postId}: $e2');
          }
        }
      }
      if (mounted) {
        setState(() {
          _joining = false;
          _error = tr('Could not reach the live server');
        });
      }
    }
  }

  void _onDiag() {
    final e = _engine;
    if (!mounted || e is! SfuLiveEngine) return;
    setState(() => _diag = e.diagnostics.value);
  }

  /// True while the host of this room has not published yet: a host who is still starting is a
  /// wait, not a failure, and the screen says which of the two it is.
  bool get _hostStarting {
    final e = _engine;
    return e is SfuLiveEngine && e.waitingForHost.value;
  }

  /// Reads the room's own answer about this person and publishes or stops accordingly. A failure
  /// here changes nothing on screen: the picture simply stays as it is.
  Future<void> _checkStage() async {
    final engine = _engine;
    if (engine is! SfuLiveEngine || !mounted) return;
    try {
      final state = await LiveApi.room(widget.postId);
      if (!mounted || _engine != engine) return;
      final mine = state.meId;
      /* the host uid counts as on stage: a guest who was handed the broadcast is no longer a
         guest in the room's lists, and reading only the guest lists stopped his own picture the
         moment he became the host */
      final onStage = state.acceptedGuest ||
          (mine.isNotEmpty && state.room.hostId == mine) ||
          (mine.isNotEmpty &&
              state.guests.any((g) => '${g['user_id'] ?? g['id'] ?? ''}' == mine));
      if (onStage && !engine.publishing) {
        await engine.startPublishing();
      } else if (!onStage && engine.publishing) {
        await engine.stopPublishing();
      }
      if (mounted) setState(() {});
    } catch (e) {
      debugPrint('live: stage read failed room=${widget.postId}: $e');
    }
  }

  /// Ending the broadcast from the side that was handed it: the guest who became the host closes
  /// the room on the site, the same call the studio's own end button makes.
  Future<void> _endAsHost() async {
    try {
      await LiveApi.end(widget.postId);
    } catch (e) {
      debugPrint('live: the handed-over host could not end the room=${widget.postId}: $e');
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..removeCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(tr('The live was not closed on the site.'))));
        return;
      }
    }
    if (mounted) Navigator.of(context).maybePop();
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
              if (_door == LiveDoor.pending && _ahead > 0) ...[
                const SizedBox(height: 14),
                Text(tr('live_queue_ahead', namedArgs: {'n': '$_ahead'}),
                    key: const ValueKey('live_door_queue'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Color(0xFFF5B942), fontSize: 13, fontWeight: FontWeight.w700)),
              ],
              if (_door == LiveDoor.pending) ...[
                const SizedBox(height: 18),
                TextButton(
                  key: const ValueKey('live_cancel_ask'),
                  onPressed: _cancelAsk,
                  child: Text(tr('Cancel request'), style: const TextStyle(color: Colors.white70)),
                ),
              ],
              /* the site answers live/request-access; the app used to ask live/request_access and
                 read the 404 as a route that does not exist */
              if (kLiveStageRequests && (_door == LiveDoor.closed || _door == LiveDoor.refused)) ...[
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
              /* what the phone saw, in the app: on a device there is no console, and the first
                 session id and the real track keys are what explain a room that will not open */
              if (_diag.isNotEmpty)
                ExpansionTile(
                  key: const ValueKey('live_diag'),
                  title: Text(tr('Details'),
                      style: const TextStyle(color: Colors.white54, fontSize: 12)),
                  children: [
                    for (final line in _diag)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
                        child: Text(line,
                            textDirection: ui.TextDirection.ltr,
                            style: const TextStyle(color: Colors.white38, fontSize: 11)),
                      ),
                  ],
                ),
            ]),
          ),
        ),
      );
    }
    final room = LiveRoomScreen(
      postId: widget.postId,
      streamAspect: _aspect,
      realtimeRoom: _rtcViewer?.room,
      /* a guest who was handed the broadcast becomes the host of the room he is watching: the end
         button is drawn only while the room's own read names this account as the host */
      onEndLive: _endAsHost,
      onGuestCamera: _rtcViewer?.guestCanPublish == true ? _toggleGuestCamera : null,
      guestCameraOn: _guestCamera != null,
      participantVideo: (uid, fill) {
        final e = _engine;
        if (e != null) {
          if (uid == _rtcViewer?.selfUid) {
            return e.localView(key: ValueKey('live_self_$uid'));
          }
          if (e is SfuLiveEngine) return e.remoteViewFor(uid, key: ValueKey('live_media_$uid'));
          return e.remoteView(key: ValueKey('live_media_$uid'));
        }
        final stream = _rtcViewer?.streamFor(uid);
        if (stream is! rtc.MediaStream) return null;
        return LiveRtcVideo(key: ValueKey('live_media_$uid'), stream: stream, cover: fill, mirror: false,
          fallback: const Center(child: Icon(Icons.live_tv, color: Colors.white24, size: 36)));
      },
      videoBuilder: (room, ended) {
        final view = _engine?.remoteView(key: const ValueKey('live_stream'));
        if (view != null) return view;
        /* nobody publishing yet: the room's cover, never a black hole */
        if (room.cover.isNotEmpty) {
          return Image.network(room.cover, fit: BoxFit.cover, errorBuilder: (_, __, ___) => siteImageFallback(icon: Icons.live_tv_outlined, size: 40));
        }
        return Container(
          color: Colors.black,
          alignment: Alignment.center,
          child: const Icon(Icons.live_tv, color: Colors.white24, size: 64),
        );
      },
    );
    if (!_hostStarting) return room;
    /* the room has no publisher yet: the host is still starting, which is a wait and not a failure.
       The line sits under the top bar and goes away the moment the first track arrives. */
    return Stack(children: [
      room,
      Positioned(
        top: 96,
        left: 16,
        right: 16,
        child: Center(
          child: Container(
            key: const ValueKey('live_host_starting'),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFF101016).withValues(alpha: 0.92),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(tr('The host is still starting'),
                style: const TextStyle(color: Colors.white70, fontSize: 12.5)),
          ),
        ),
      ),
    ]);
  }
}
