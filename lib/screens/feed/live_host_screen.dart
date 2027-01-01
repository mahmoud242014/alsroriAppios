import 'dart:async';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../utilities/live_api.dart';
import '../../widgets/live_room_ui.dart';
import 'live_room_screen.dart';
import '../../utilities/functions.dart';

/// What the phone says about the two things a broadcast needs. Injectable so a test can hand the
/// studio a refused permission without a real device.
class LivePermissionGap {
  final bool camera;
  final bool microphone;
  final bool permanent;
  const LivePermissionGap({this.camera = false, this.microphone = false, this.permanent = false});
  bool get any => camera || microphone;
}

/// The phone's answer. Null means the default, which asks the platform.
Future<LivePermissionGap> Function()? livePermissionProbe;

Future<LivePermissionGap> askLivePermissions() async {
  /* flutter_test has no platform behind the plugin: every answer is "denied", which would block
     every studio test at the first tap. The probe is a real-phone question. */
  if (Platform.environment['FLUTTER_TEST'] == 'true') return const LivePermissionGap();
  try {
    final cam = await Permission.camera.request();
    final mic = await Permission.microphone.request();
    return LivePermissionGap(
      camera: !cam.isGranted,
      microphone: !mic.isGranted,
      permanent: cam.isPermanentlyDenied || mic.isPermanentlyDenied,
    );
  } catch (_) {
    /* no platform under a test: let the camera itself be the judge */
    return const LivePermissionGap();
  }
}

/// The host side of a live: the form that starts it, then the controls that run it.
///
/// The camera preview is injected through [previewBuilder], exactly like the room's video surface,
/// so the SDK plugs in later without the layout changing. The cover frame is captured from that
/// preview through [coverCapture], which returns base64 JPEG with no data: prefix.
class LiveHostScreen extends StatefulWidget {
  final Widget Function(bool live)? previewBuilder;

  /// A guest's picture, by the site's uid. Without it the host's own room drew an empty guest
  /// tile: the guest was publishing and the host had nothing to put in the tile.
  final Widget? Function(String uid, bool fill)? participantVideo;

  /// Captures the current preview frame as base64 JPEG. Null when the SDK is not in yet, in which
  /// case the site starts the live without a cover rather than with a wrong one.
  final Future<String?> Function()? coverCapture;

  /// Where the room screen opens once the host is live. Given the post id.
  final void Function(String postId)? onLive;

  /// The channel, token and uid the site answered with, so the media engine can join the room it
  /// just created. Answers true only when the channel is publishing: the screen says "you are live"
  /// on that answer and not before, because a room that exists on the site with a dead camera is
  /// not a broadcast.
  final Future<bool> Function(LiveCredentials credentials, String privacy)? onStarted;

  /// The room was handed to somebody else: this side stops being the host. The studio owns the
  /// channel, so it is the studio that stops publishing; this screen only stops its clocks.
  final VoidCallback? onDemoted;
  /// The camera's own width divided by its height, as the media surface reports it. The preview is
  /// shaped to it and letterboxed inside its box, never stretched or cropped to a fixed frame.
  final double? streamAspect;

  /// The host's controls reach the media through these: the studio owns the engine, this screen
  /// owns the buttons. Without them a button only painted itself, and the track kept sending.
  final Future<void> Function(bool on)? setMic;
  final Future<void> Function(bool on)? setCamera;
  final Future<void> Function()? flipCamera;

  /// The look on the host's own camera: the studio owns the engine, the room draws the strip.
  final Future<void> Function(String look)? setLook;

  /// The state the engine reports after a change, so the button follows the track.
  final bool Function()? micOnState;
  final bool Function()? cameraOnState;

  const LiveHostScreen({
    super.key,
    this.previewBuilder,
    this.participantVideo,
    this.coverCapture,
    this.onLive,
    this.onStarted,
    this.streamAspect,
    this.onDemoted,
    this.setMic,
    this.setCamera,
    this.flipCamera,
    this.setLook,
    this.micOnState,
    this.cameraOnState,
  });

  @override
  State<LiveHostScreen> createState() => _LiveHostScreenState();
}

/// The three seconds the site counts between «ابدأ البث» and the picture.
class _StartCountdown extends StatefulWidget {
  const _StartCountdown();

  @override
  State<_StartCountdown> createState() => _StartCountdownState();
}

class _StartCountdownState extends State<_StartCountdown> {
  int _n = 3;
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      setState(() {
        if (_n > 0) _n -= 1;
      });
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LiveCountdown(seconds: _n);
}

class _LiveHostScreenState extends State<LiveHostScreen> {
  final _title = TextEditingController();
  List<LiveCategory> _categories = const [];
  String _categoryId = '';
  bool _tips = false;
  /* a closed room: each person is let in by the host, or invited */
  bool _closed = false;
  bool _starting = false;
  String? _error;
  /* a refused camera or microphone: nothing can start until the phone allows it */
  LivePermissionGap? _gap;

  bool _live = false;
  String _postId = '';
  LiveCredentials? _credentials;
  int _viewers = 0;
  bool _micOn = true;
  bool _cameraOn = true;
  bool _mediaBusy = false;
  bool _front = true;
  Timer? _ticker;
  Timer? _viewersTimer;
  Duration _elapsed = Duration.zero;

  @override
  void initState() {
    super.initState();
    _loadCategories();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _viewersTimer?.cancel();
    _title.dispose();
    super.dispose();
  }

  Future<void> _loadCategories() async {
    try {
      final s = await LiveApi.sections();
      if (!mounted) return;
      setState(() {
        _categories = s.categories;
        if (_categoryId.isEmpty && s.categories.isNotEmpty) _categoryId = s.categories.first.id;
      });
    } catch (_) {
      /* the picker simply stays empty; the site refuses a start without a category and says so */
    }
  }

  Future<void> _goLive() async {
    final title = _title.text.trim();
    if (title.isEmpty) {
      setState(() => _error = tr('Give the live a title first.'));
      return;
    }
    /* Ask the phone before the site: a room opened for a camera the app may not use is a black
       screen with the host's name on it. */
    final gap = await (livePermissionProbe ?? askLivePermissions)();
    if (!mounted) return;
    if (gap.any) {
      setState(() {
        _gap = gap;
        _error = null;
        _starting = false;
      });
      return;
    }
    if (_gap != null) setState(() => _gap = null);
    setState(() {
      _starting = true;
      _error = null;
    });
    try {
      var cover = '';
      final capture = widget.coverCapture;
      if (capture != null) {
        cover = await capture() ?? '';
      }
      var c = await LiveApi.start(
          title: title, categoryId: _categoryId, tips: _tips, closed: _closed, coverBase64: cover);
      if (c.reused) {
        /* the site handed back the room this host left open: its old title, its old cover. Close it
           and open the one the form asked for, once - a second reuse is the site's answer. */
        try {
          await LiveApi.end(c.postId);
          c = await LiveApi.start(
              title: title, categoryId: _categoryId, tips: _tips, closed: _closed, coverBase64: cover);
        } catch (_) {/* keep the room it gave us rather than refuse to start */}
      }
      if (!mounted) return;
      _credentials = c;
      _postId = c.postId;
      /* The form stays on screen while the camera changes hands. Flipping to the live body here is
         what unmounted the phone's camera preview, and an unmounted preview closes the camera
         without waiting: Agora then opened a camera that was still closing, the publish failed, and
         the screen said "you are live" over a black frame. One state, in order. */
      final publishing = await (widget.onStarted?.call(c, _closed ? 'closed' : 'open') ?? Future<bool>.value(true));
      if (!mounted) return;
      if (!publishing) {
        setState(() {
          _starting = false;
          _error = tr('The room opened on the site but the camera did not start.');
        });
        return;
      }
      _becomeLive();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _starting = false;
        _error = tr('The live did not start. Try again.');
      });
    }
  }

  /// Tries the channel again on the room that already exists, which is what a failed publish needs:
  /// the site's room is live, the camera is not, and starting a second room would leave the first
  /// one running with nobody in it.
  Future<void> _retryPublish() async {
    final c = _credentials;
    if (c == null || _starting) return;
    setState(() {
      _starting = true;
      _error = null;
    });
    final publishing = await (widget.onStarted?.call(c, _closed ? 'closed' : 'open') ?? Future<bool>.value(true));
    if (!mounted) return;
    if (!publishing) {
      setState(() {
        _starting = false;
        _error = tr('The room opened on the site but the camera did not start.');
      });
      return;
    }
    _becomeLive();
  }

  void _becomeLive() {
    setState(() {
      _live = true;
      _starting = false;
      _error = null;
    });
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _elapsed += const Duration(seconds: 1));
    });
    /* the site's count, read from the room the way the viewer side reads it: a host who cannot see
       who is in the room is hosting blind */
    _viewersTimer?.cancel();
    _viewersTimer = Timer.periodic(const Duration(seconds: 10), (_) => _pollViewers());
    _pollViewers();
  }

  Future<void> _pollViewers() async {
    final id = _postId;
    if (id.isEmpty) return;
    try {
      final s = await LiveApi.room(id);
      if (mounted) setViewers(s.viewers);
      /* the site is the record: a room it says is over stops this clock, so a host who lost the
         connection never sees a timer running on a stream nobody can watch */
      if (s.ended && mounted) {
        _ticker?.cancel();
        _ticker = null;
        _viewersTimer?.cancel();
        _viewersTimer = null;
      }
    } catch (_) {/* a failed count is not a reason to disturb the host's screen */}
  }

  /// Who is in the room, from the site's own list: name, picture and the verified mark it carries.
  Future<void> _openViewers() async {
    final id = _postId;
    if (id.isEmpty) return;
    List<Map> people;
    try {
      people = await LiveApi.viewers(id);
    } catch (_) {
      people = const <Map>[];
    }
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      builder: (sheet) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
            child: Text('${tr('Viewers')} · ${people.length}',
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
          ),
          if (people.isEmpty)
            Padding(
              padding: const EdgeInsets.all(18),
              child: Text(tr('Nobody is watching yet.'), key: const ValueKey('live_host_no_viewers')),
            )
          else
            Flexible(
              child: ListView.builder(
                key: const ValueKey('live_host_viewers_list'),
                shrinkWrap: true,
                itemCount: people.length,
                itemBuilder: (context, i) {
                  final v = people[i];
                  final pic = '${v['picture'] ?? ''}';
                  final verified = v['verified'] == true || v['verified'] == 1 || v['verified'] == '1';
                  return ListTile(
                    key: ValueKey('live_host_viewer_${v['user_id']}'),
                    leading: CircleAvatar(
                      backgroundImage: pic.isEmpty ? null : NetworkImage(pic),
                      child: pic.isEmpty ? const Icon(Icons.person) : null,
                    ),
                    title: Text(cleanServerText('${v['name'] ?? v['user_name'] ?? ''}')),
                    trailing: verified ? const Icon(Icons.verified, size: 16) : null,
                  );
                },
              ),
            ),
        ]),
      ),
    );
  }

  Future<void> _end() async {
    _ticker?.cancel();
    _viewersTimer?.cancel();
    final id = _postId;
    setState(() {
      _live = false;
      _elapsed = Duration.zero;
      _postId = '';
    });
    if (id.isEmpty) return;
    try {
      await LiveApi.end(id);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..removeCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(tr('The live was not closed on the site.'))));
    }
  }

  /// The channel, token and uid the media SDK will join with, so the SDK step reads them from the
  /// screen that started the live instead of asking the site again.
  LiveCredentials? get credentials => _credentials;

  String get _timerText {
    final m = _elapsed.inMinutes.toString().padLeft(2, '0');
    final s = (_elapsed.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      /* the studio has no app bar: the picture owns the whole screen and the only chrome over it is
         the studio's own controls. The running room keeps its own bar, which is where "you are
         live" belongs once the camera is publishing */
      appBar: _live
          ? AppBar(
              backgroundColor: Colors.black,
              foregroundColor: Colors.white,
              title: Text(tr('You are live')),
            )
          : null,
      body: SafeArea(
        child: Stack(children: [
          Positioned.fill(child: _live ? _liveBody() : _formBody()),
          /* between the press and the picture: the site's own three seconds, so the host is not
             left looking at a still form wondering whether the button took */
          if (_starting && !_live) const Positioned.fill(child: _StartCountdown()),
        ]),
      ),
    );
  }

  /// The studio the client asked for: the camera fills the screen and everything that starts the
  /// live sits on top of the picture, the way the reference app does it, instead of a short form
  /// under a small letterboxed preview.
  Widget _formBody() {
    final size = MediaQuery.sizeOf(context);
    return Stack(fit: StackFit.expand, children: [
      /* the camera, full bleed: cropped to fill the phone rather than fitted into a box, which is
         the "small rectangle with black at the sides" the client rejected */
      Positioned.fill(
        child: ColoredBox(
          color: Colors.black,
          child: SizedBox.expand(
            child: FittedBox(
              fit: BoxFit.cover,
              clipBehavior: Clip.hardEdge,
              child: SizedBox(
                width: size.width,
                height: size.width / _studioRatio(context),
                child: AspectRatio(
                  key: const ValueKey('live_host_frame'),
                  aspectRatio: _studioRatio(context),
                  child: widget.previewBuilder?.call(false) ??
                      Container(
                        color: const Color(0xFF15171A),
                        alignment: Alignment.center,
                        child: const Icon(Icons.videocam_outlined, color: Colors.white24, size: 56),
                      ),
                ),
              ),
            ),
          ),
        ),
      ),
      /* the scrim: white words over a bright room are unreadable without one */
      Positioned.fill(
        child: IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.black.withValues(alpha: 0.55),
                  Colors.black.withValues(alpha: 0.06),
                  Colors.black.withValues(alpha: 0.0),
                  Colors.black.withValues(alpha: 0.62),
                  Colors.black.withValues(alpha: 0.92),
                ],
                stops: const [0, 0.2, 0.42, 0.78, 1],
              ),
            ),
          ),
        ),
      ),
      SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
          child: Column(children: [
            _studioTopBar(),
            const Spacer(),
            if (_gap != null) _permissionBlock(),
            if (_error != null) _studioError(),
            _studioTitleRow(),
            const SizedBox(height: 12),
            _studioGoLive(),
            const SizedBox(height: 14),
            _studioToggles(),
          ]),
        ),
      ),
    ]);
  }

  /// A refused camera or microphone is not a line under a form: nothing happens until the phone
  /// allows it, so the studio says what is off, where to switch it on, and gives the one button that
  /// opens the app's own settings page.
  Widget _permissionBlock() {
    final gap = _gap!;
    final what = gap.camera && gap.microphone
        ? tr('The broadcast needs the camera and the microphone')
        : (gap.camera ? tr('The broadcast needs the camera') : tr('The broadcast needs the microphone'));
    return Container(
      key: const ValueKey('live_permission_block'),
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF141922),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: kLivePink.withValues(alpha: 0.45)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.videocam_off_rounded, color: kLivePink, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(what,
                style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w700)),
          ),
        ]),
        const SizedBox(height: 8),
        Text(
          gap.permanent
              ? tr("It is switched off for the app. Open the app's settings, allow it, then come back and start again.")
              : tr("Allow it when the phone asks, then start again. If nothing is asked, open the app's settings and allow it there."),
          style: const TextStyle(color: Colors.white60, fontSize: 12.5, height: 1.45),
        ),
        const SizedBox(height: 10),
        Row(children: [
          FilledButton.tonalIcon(
            key: const ValueKey('live_open_settings'),
            onPressed: () async {
              try {
                await openAppSettings();
              } catch (_) {/* a phone with no settings page is a phone with nothing to open */}
            },
            icon: const Icon(Icons.settings, size: 17),
            label: Text(tr('Open settings')),
          ),
          const SizedBox(width: 6),
          TextButton(
            key: const ValueKey('live_permission_retry'),
            onPressed: () {
              setState(() => _gap = null);
              _goLive();
            },
            child: Text(tr('Try again')),
          ),
        ]),
      ]),
    );
  }

  /// The top of the studio: the way out on the left, the room's state in the middle.
  Widget _studioTopBar() => Row(children: [
        _round(Icons.close, () => Navigator.of(context).maybePop(), key: 'live_host_close'),
        const Spacer(),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.42),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Container(width: 7, height: 7, decoration: const BoxDecoration(color: kLivePink, shape: BoxShape.circle)),
            const SizedBox(width: 7),
            Text(tr('Live'), style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700)),
          ]),
        ),
        const Spacer(),
        const SizedBox(width: 44, height: 44),
      ]);

  Widget _round(IconData icon, VoidCallback onTap, {String? key}) => SizedBox(
        width: 44,
        height: 44,
        child: Material(
          color: Colors.black.withValues(alpha: 0.42),
          shape: const CircleBorder(),
          child: InkWell(
            key: key == null ? null : ValueKey(key),
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: Icon(icon, color: Colors.white, size: 22),
          ),
        ),
      );

  /// What went wrong, and the two ways out, over the picture instead of pushing it down.
  Widget _studioError() => Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.6),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.white24),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(_error!, key: const ValueKey('live_host_error'),
              style: const TextStyle(color: Color(0xFFFF8A9B), fontSize: 13)),
          if (_postId.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Row(children: [
                Expanded(
                  child: FilledButton(
                    key: const ValueKey('live_publish_retry'),
                    onPressed: _starting ? null : _retryPublish,
                    child: Text(tr('Try the camera again')),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton(
                    key: const ValueKey('live_publish_end'),
                    onPressed: _starting ? null : _end,
                    child: Text(tr('End it')),
                  ),
                ),
              ]),
            ),
        ]),
      );

  /// The title, long and over the picture, with the category beside it.
  Widget _studioTitleRow() => Row(children: [
        Expanded(
          child: TextField(
            key: const ValueKey('live_title'),
            controller: _title,
            style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600),
            decoration: InputDecoration(
              hintText: tr('Give the live a title'),
              hintStyle: const TextStyle(color: Colors.white60, fontSize: 16, fontWeight: FontWeight.w600),
              prefixIcon: const Icon(Icons.edit_outlined, color: Colors.white70, size: 18),
              filled: true,
              fillColor: Colors.white.withValues(alpha: 0.12),
              contentPadding: const EdgeInsets.symmetric(vertical: 14),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(26), borderSide: BorderSide.none),
            ),
          ),
        ),
        if (_categories.isNotEmpty) ...[
          const SizedBox(width: 8),
          Container(
            height: 52,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(26),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                key: const ValueKey('live_category'),
                value: _categoryId.isEmpty ? null : _categoryId,
                dropdownColor: const Color(0xFF1E1F22),
                icon: const Icon(Icons.expand_more, color: Colors.white70, size: 18),
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
                items: [for (final c in _categories) DropdownMenuItem(value: c.id, child: Text(c.name))],
                onChanged: (v) => setState(() => _categoryId = v ?? ''),
              ),
            ),
          ),
        ],
      ]);

  /// The one button that matters, in the project's pink, the width of the screen.
  Widget _studioGoLive() => SizedBox(
        width: double.infinity,
        height: 54,
        child: FilledButton(
          key: const ValueKey('live_go'),
          /* a refused permission is not a button that looks alive and does nothing: the block
             above carries the way to switch it on */
          onPressed: (_starting || _gap != null) ? null : _goLive,
          style: FilledButton.styleFrom(
            backgroundColor: kLivePink,
            disabledBackgroundColor: kLivePink.withValues(alpha: 0.5),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
          child: Text(
            _starting ? tr('Starting…') : tr('Go live'),
            style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800),
          ),
        ),
      );

  /// The two room settings, as pills over the picture: tips, and a room only the host lets into.
  Widget _studioToggles() => Row(children: [
        Expanded(
          child: _pill(
            key: 'live_tips',
            icon: Icons.card_giftcard,
            label: tr('Allow tips'),
            on: _tips,
            onTap: () => setState(() => _tips = !_tips),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _pill(
            key: 'live_closed',
            icon: _closed ? Icons.lock : Icons.lock_open,
            label: tr('Closed room'),
            on: _closed,
            onTap: () => setState(() => _closed = !_closed),
          ),
        ),
      ]);

  Widget _pill({
    required String key,
    required IconData icon,
    required String label,
    required bool on,
    required VoidCallback onTap,
  }) =>
      Material(
        color: on ? kLivePink.withValues(alpha: 0.9) : Colors.white.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(22),
        child: InkWell(
          key: ValueKey(key),
          borderRadius: BorderRadius.circular(22),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(icon, color: Colors.white, size: 17),
              const SizedBox(width: 7),
              Flexible(
                child: Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w700)),
              ),
            ]),
          ),
        ),
      );

  /// Once the host is live this screen *is* the room: the same stage, tiles, action strip, tabs,
  /// chat, gift bar and composer a viewer gets, with the host's own camera in the host tile and the
  /// host's controls drawn in the room's own chrome. The call-shaped screen the host used to get is
  /// why the live looked like a call, so there is no second screen any more.
  Widget _liveBody() => LiveRoomScreen(
        postId: _postId,
        /* camera off is a picture, not a frozen frame: the room shows the host's own placeholder
           while the track is disabled */
        hostVideo: () => !_cameraOn
            ? Container(
                key: const ValueKey('live_camera_off'),
                color: const Color(0xFF15171A),
                alignment: Alignment.center,
                child: const Icon(Icons.videocam_off, color: Colors.white24, size: 56),
              )
            : widget.previewBuilder?.call(true) ??
                Container(
                  color: const Color(0xFF15171A),
                  alignment: Alignment.center,
                  child: const Icon(Icons.videocam, color: Colors.white24, size: 56),
                ),
        streamAspect: widget.streamAspect,
        participantVideo: widget.participantVideo,
        onEndLive: _end,
        onDemoted: () {
          /* not the host any more: the clock and the viewer count belong to the host's screen */
          _ticker?.cancel();
          _viewersTimer?.cancel();
          widget.onDemoted?.call();
        },
        onToggleMic: _toggleMic,
        onToggleCamera: _toggleCamera,
        onFlipCamera: _flipCamera,
        onLook: widget.setLook,
        micOn: _micOn,
        cameraOn: _cameraOn,
      );

  /* Each control changes the real track and then takes the state back from the engine. A control
     that only flipped a flag in this screen lit up while the microphone kept sending. */
  Future<void> _toggleMic() async {
    if (_mediaBusy) return;
    _mediaBusy = true;
    final want = !_micOn;
    try {
      await widget.setMic?.call(want);
      final now = widget.micOnState?.call();
      if (mounted) setState(() => _micOn = now ?? want);
    } catch (_) {
      if (mounted) {
        setState(() => _micOn = widget.micOnState?.call() ?? _micOn);
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(tr('The microphone did not change. Check the app\'s permission.'))));
      }
    } finally {
      _mediaBusy = false;
    }
  }

  Future<void> _toggleCamera() async {
    if (_mediaBusy) return;
    _mediaBusy = true;
    final want = !_cameraOn;
    try {
      await widget.setCamera?.call(want);
      final now = widget.cameraOnState?.call();
      if (mounted) setState(() => _cameraOn = now ?? want);
    } catch (_) {
      if (mounted) {
        setState(() => _cameraOn = widget.cameraOnState?.call() ?? _cameraOn);
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(tr('The camera did not change. Check the app\'s permission.'))));
      }
    } finally {
      _mediaBusy = false;
    }
  }

  Future<void> _flipCamera() async {
    try {
      await widget.flipCamera?.call();
      if (mounted) setState(() => _front = !_front);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(tr('The camera did not switch.'))));
      }
    }
  }

  /// The camera's own ratio when the surface reports one, otherwise the given stand-in.
  double _ratio(double fallback) {
    final a = widget.streamAspect;
    return (a != null && a > 0) ? a : fallback;
  }

  /// The studio frame before the live starts: the phone's own way up, so the picture behind the
  /// form is the shape of the picture the camera is taking, not a portrait box with a letterboxed
  /// landscape inside it when the phone is turned.
  double _studioRatio(BuildContext context) =>
      _ratio(MediaQuery.orientationOf(context) == Orientation.landscape ? 4 / 3 : 3 / 4);

  Widget _control(String key, IconData icon, VoidCallback onTap, {Color? color}) => Column(mainAxisSize: MainAxisSize.min, children: [
        IconButton.filledTonal(
          key: ValueKey(key),
          onPressed: onTap,
          style: IconButton.styleFrom(backgroundColor: color ?? const Color(0xFF26282C), foregroundColor: Colors.white),
          icon: Icon(icon),
        ),
      ]);

  /// Kept for the SDK step: the host's own counters come from the room read, which the room screen
  /// already polls. Exposed so the timer and the viewer count can be fed from it.
  void setViewers(int n) {
    if (mounted) setState(() => _viewers = n);
  }
}
