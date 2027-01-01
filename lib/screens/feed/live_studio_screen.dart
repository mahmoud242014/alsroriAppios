import 'dart:async';

import 'package:flutter/material.dart';

import '../../utilities/live_api.dart';
import '../../utilities/live_engine.dart';
import '../../utilities/live_sfu_engine.dart';
import '../../utilities/live_room_announcer.dart';
import '../../utilities/live_site.dart';
import '../../widgets/live_camera_preview.dart';
import 'live_host_screen.dart';
import 'live_watch_screen.dart';

/// Going live from the app.
///
/// The studio itself is [LiveHostScreen]: the title, the category, the tips switch, the cover and
/// the start and end buttons. This screen supplies what the studio cannot own: the camera. It joins
/// the room the site answers with as its broadcaster, shows the host their own picture, and takes
/// the cover frame from it.
///
/// The camera opens while the form is being filled, as the site's studio does, and the channel
/// takes the picture over the moment the site answers the start. A refused permission or a camera
/// another app is using is said in one plain sentence inside the frame, never a fake picture.
/// The camera changes hands before the channel opens it: the preview lets go first, then the
/// publish starts. Exposed so the order itself can be proven without a camera on the test machine,
/// because getting it the wrong way round is exactly what made the studio say the camera failed.
Future<void> handOverCamera({
  required Future<void> Function() release,
  required Future<void> Function() start,
}) async {
  await release();
  await start();
}

class LiveStudioScreen extends StatefulWidget {
  const LiveStudioScreen({super.key});

  @override
  State<LiveStudioScreen> createState() => _LiveStudioScreenState();
}

class _LiveStudioScreenState extends State<LiveStudioScreen> {
  LiveEngine? _engine;
  double? _aspect;

  /// The site's own view of this room: ready once the channel is publishing, a ping a minute, end
  /// when the host stops. Without it the room is real on Agora and invisible on the site.
  LiveReporter? _reporter;

  /// The room as the site's realtime server knows it. The SFU carries the picture, but a viewer's
  /// join is answered `join_denied ... reason: ended` until this side sends `live:create`: the
  /// server keeps its own list of rooms and nothing else fills it.
  LiveRoomAnnouncer? _announcer;

  /// The phone's own camera, held by the preview while the form is filled. The studio lets it go
  /// before the channel opens the camera for publishing.
  final GlobalKey<LiveCameraPreviewState> _preview = GlobalKey<LiveCameraPreviewState>();

  @override
  void dispose() {
    /* the studio going away while a room is still live is the line that explains a broadcast that
       died on the server while the phone kept counting: without it there is nothing to read */
    if (_engine != null) {
      debugPrint('live: the studio screen was disposed while live room=$_livePostId');
    }
    /* backing out of the screen is still stopping: the site has to hear it, on both surfaces */
    _reporter?.end();
    _reporter = null;
    _announcer?.end();
    _announcer = null;
    final e = _engine;
    _engine = null;
    if (e != null) {
      e.leave();
      e.dispose();
    }
    super.dispose();
  }

  /// The room this studio is publishing into, kept here so a lost broadcast can name it.
  String _livePostId = '';

  /// True once the server is known to have lost this broadcast. The screen says so instead of
  /// counting a live that is not there.
  bool _publishLost = false;

  void _onPublishAlive() {
    final e = _engine;
    if (e is! SfuLiveEngine) return;
    if (e.publishAlive.value || _publishLost) return;
    unawaited(_publishLostNow(e));
  }

  Future<void> _publishLostNow(SfuLiveEngine e) async {
    if (!mounted || _publishLost) return;
    setState(() => _publishLost = true);
    final post = _livePostId;
    /* the site's own row and the socket room both stop with it: the phone must not be the only
       place that still believes this live exists */
    try {
      await _reporter?.end();
    } catch (_) {}
    _reporter = null;
    try {
      await e.stopPublishing();
    } catch (_) {}
    _announcer?.end();
    _announcer = null;
    if (post.isNotEmpty) {
      try {
        await LiveApi.end(post);
      } catch (_) {}
    }
    if (mounted) setState(() {});
  }

  Future<bool> _started(LiveCredentials c, String privacy) async {
    try {
      /* the preview lets go of the camera first: one camera, one owner, before the publish. The
         form is still on screen at this point, so the preview is alive to be asked; when it is not,
         that is the handover racing the state change and it is worth a line in the log */
      final preview = _preview.currentState;
      if (preview == null) {
        debugPrint('live: the studio preview was gone before the handover room=${c.postId}');
      }
      /* the room has to exist on the socket before anybody can come in: announcing it first means
         a viewer who opens the room while the camera is still starting is let in rather than told
         the live has ended */
      if (_announcer == null || !(_announcer?.created ?? false)) {
        _announcer ??= LiveRoomAnnouncer();
        final announced = await _announcer!.announce(
            roomId: c.postId, title: c.title.isEmpty ? 'live' : c.title, privacy: privacy);
        if (!announced) {
          debugPrint('live: the room was not announced on the socket room=${c.postId}');
        }
      }
      late final LiveEngine e;
      await handOverCamera(
        release: () async => await preview?.release(),
        start: () async {
          e = await createLiveEngine();
          await e.join(credentials: c, host: true);
        },
      );
      if (!mounted) {
        await e.dispose();
        return false;
      }
      e.streamAspect.addListener(_onAspect);
      final started = e;
      if (started is SfuLiveEngine) started.publishAlive.addListener(_onPublishAlive);
      setState(() {
        _engine = e;
        _livePostId = c.postId;
        _aspect = e.streamAspect.value;
        _publishLost = false;
      });
      /* the channel is publishing: tell the site, so the room exists for everybody else */
      _reporter = LiveReporter(
        postId: c.postId,
        onFailure: (what, message) => debugPrint('live: site $what refused: $message'),
      )..start();
      return true;
    } catch (e, st) {
      /* the room exists on the site even if the app cannot publish. The host screen owns that one
         state and says it once; the reason belongs in the log, because "the camera could not start"
         is a symptom and the reason is what gets fixed */
      debugPrint('live: the channel could not publish room=${c.postId}: $e\n$st');
      return false;
    }
  }

  void _onAspect() {
    final a = _engine?.streamAspect.value;
    if (mounted && a != _aspect) setState(() => _aspect = a);
  }

  /// After a handover this phone is no longer the broadcaster: it stops sending its picture and
  /// keeps watching, which is the state the site's demoted host lands in.
  Future<void> _stopPublishingAsDemotedHost() async {
    final e = _engine;
    if (e == null || !e.publishing) return;
    try {
      await e.stopPublishing();
    } catch (err) {
      /* logged rather than swallowed: a demoted host that keeps publishing is the defect the site
         had, and the only way to know it happened is this line */
      debugPrint('live: the demoted host could not stop publishing: $err');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Stack(children: [
      LiveHostScreen(
      streamAspect: _aspect,
      previewBuilder: (live) {
        final view = _engine?.localView(key: const ValueKey('live_host_camera'));
        if (view != null) return view;
        /* the live exists but the channel has not taken over yet: the phone's own camera keeps the
           studio looking like the site's */
        return LiveCameraPreview(key: _preview);
      },
      participantVideo: (uid, fill) {
        final engine = _engine;
        if (engine is SfuLiveEngine) {
          return engine.remoteViewFor(uid, key: ValueKey('live_media_$uid'));
        }
        return engine?.remoteView(key: ValueKey('live_media_$uid'));
      },
      coverCapture: () async => await _engine?.captureCover() ?? '',
      /* the host's controls change the real tracks, and the buttons read the state back */
      setMic: (on) async => await _engine?.setMuted(!on),
      setCamera: (on) async => await _engine?.setCameraEnabled(on),
      flipCamera: () async => await _engine?.switchCamera(),
      setLook: (look) async => await _engine?.setLook(look),
      micOnState: () => _engine?.micOn ?? true,
      cameraOnState: () => _engine?.cameraOn ?? true,
      onStarted: _started,
      /* the room changed hands: the old host stops publishing but stays in the room as a viewer.
         Leaving or closing the screen would end the broadcast, which is exactly what the site
         fixed on its own room page. */
      onDemoted: () => unawaited(_stopPublishingAsDemotedHost()),
      onLive: (postId) {
        /* the host can look at their own room the way a viewer sees it */
        Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => LiveWatchScreen(postId: postId)));
      },
      ),
      if (_publishLost)
        Positioned(
          left: 0,
          right: 0,
          bottom: 96,
          child: IgnorePointer(
            child: Container(
              key: const ValueKey('live_publish_lost'),
              margin: const EdgeInsets.symmetric(horizontal: 16),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                  color: const Color(0xFFB3261E), borderRadius: BorderRadius.circular(12)),
              child: const Text('انقطع البث — السيرفر لم يعد يستقبل من هذا الجهاز',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white, fontSize: 13)),
            ),
          ),
        ),
    ]);
  }
}
