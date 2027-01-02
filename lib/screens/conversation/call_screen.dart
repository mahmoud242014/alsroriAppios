import 'dart:async';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:characters/characters.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../utilities/call_diagnostics.dart';
import '../../utilities/call_socket_engine.dart' show callDiagnostics, callDropped;
import '../../utilities/functions.dart' show absoluteImageUrl;
import '../../widgets/family_badge.dart' show VerifiedMarks;

/// Where a call is in its life. One screen draws all of them, so the person never sees a dialog
/// pretending to be a call.
enum CallStage { outgoing, incoming, connected, ended }

/// Whether the call carries video. An audio call that turns on the camera becomes [video] without
/// leaving the screen.
enum CallKind { audio, video }

/// A full-screen call: ringing out, ringing in, connected, ended, audio or video.
///
/// The layout follows the site's own call screen, because that is the one the person already knows:
/// the other side fills the window, their own picture sits in a small window they can drag anywhere
/// in the upper part of the screen (it snaps to the nearest corner, and the control row is laid out
/// below it, so it can never cover the buttons), tapping that small window swaps the two pictures,
/// and the name, the verified tick and the timer sit together above the controls.
///
/// The media is injected through [remoteBuilder] and [localBuilder] so the RTC SDK plugs in later
/// without this layout changing. Everything here is layout and state, which is what makes it
/// testable without a device.
class CallScreen extends StatefulWidget {
  final String peerName;
  final String peerAvatar;

  /// The other person's verified tick, when the conversation already told us. The web takes this
  /// from its own poll; here it comes from the chat payload, so an unknown answer draws nothing
  /// rather than a tick that might be wrong.
  final bool peerVerified;

  final CallKind kind;
  final CallStage stage;

  /// Called when the person answers, declines, hangs up, mutes, switches the speaker, turns the
  /// camera on or off, flips the camera, asks for the gift sheet, or minimises the call.
  final VoidCallback? onAccept;
  final VoidCallback? onDecline;
  final VoidCallback? onHangUp;
  final void Function(bool muted)? onMute;
  final void Function(bool speaker)? onSpeaker;
  final void Function(bool on)? onCamera;
  final VoidCallback? onFlipCamera;
  final VoidCallback? onMinimise;

  /// Opens the app's own gift sheet for the other person. No button is drawn without it.
  final VoidCallback? onGift;

  /// The camera's look, by the live studio's names. A call and a broadcast are the same camera.
  final Future<void> Function(String look)? onLook;

  /// The other side's video. Null until the SDK is in.
  final Widget Function()? remoteBuilder;

  /// Whether the other side's picture is actually arriving. False while their camera is off or the
  /// first frame has not been decoded: the window then shows the person instead of a black rectangle
  /// that reads as a broken call.
  final bool remoteVideoLive;

  /// One line about this side of the call, drawn only in the diagnostics build.
  final String? diagnostics;

  /// The local preview, drawn as a small draggable corner picture inside the call surface.
  final Widget Function()? localBuilder;

  /// The state the engine actually starts in, so the buttons tell the truth from the first frame:
  /// a video call comes up with the speaker and the camera on, a voice call with neither.
  final bool initialSpeaker;
  final bool initialCameraOn;

  /// Replaces the status line when the call is up but the media is not. The screen keeps drawing -
  /// the details panel is exactly what has to stay reachable when a call carries nothing - and the
  /// line says the truth instead of counting a timer over a silent call.
  final String? statusOverride;

  const CallScreen({
    super.key,
    required this.peerName,
    required this.peerAvatar,
    this.peerVerified = false,
    this.kind = CallKind.audio,
    this.stage = CallStage.incoming,
    this.onAccept,
    this.onDecline,
    this.onHangUp,
    this.onMute,
    this.onSpeaker,
    this.onCamera,
    this.onFlipCamera,
    this.onMinimise,
    this.onGift,
    this.onLook,
    this.remoteBuilder,
    this.remoteVideoLive = true,
    this.diagnostics,
    this.localBuilder,
    this.initialSpeaker = false,
    this.initialCameraOn = false,
    this.statusOverride,
  });

  @override
  State<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends State<CallScreen> {
  /// How far the small window stays from every edge, the same 8 the web uses.
  static const double _margin = 8;

  /// A tap that moves less than this is a tap, not a drag: without it, reaching for the swap
  /// gesture nudges the window and snaps it to another corner.
  static const double _dragSlack = 6;

  late CallKind _kind = widget.kind;
  late CallStage _stage = widget.stage;
  bool _muted = false;
  bool _speaker = false;

  /// The look this person picked, so the chip they tapped is the one that reads as on.
  String _look = '';
  bool _cameraOn = false;
  bool _controlsShown = true;

  /// Which picture is big. False is the other person filling the screen, true is the person's own.
  bool _swapped = false;

  /// The corner the small window is parked in, and where the finger has it while dragging. The
  /// corner is kept rather than a pixel position so the window lands in the same place after a
  /// rotation or a swap, exactly as the web keeps it in the call rather than in the element.
  int _corner = 1; // 0 top-left, 1 top-right, 2 bottom-left, 3 bottom-right
  Offset? _dragAt;
  Offset _dragFrom = Offset.zero;
  Offset _dragBy = Offset.zero;
  bool _dragging = false;

  Duration _elapsed = Duration.zero;
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    /* start from the route and the camera the engine was actually given, not from a guess */
    _speaker = widget.initialSpeaker;
    _cameraOn = widget.initialCameraOn;
    if (_stage == CallStage.connected) _startTimer();
  }

  @override
  void didUpdateWidget(CallScreen old) {
    super.didUpdateWidget(old);
    if (widget.stage != old.stage) {
      _stage = widget.stage;
      if (_stage == CallStage.connected) _startTimer();
      if (_stage == CallStage.ended) _ticker?.cancel();
    }
    if (widget.kind != old.kind) _kind = widget.kind;
  }

  void _startTimer() {
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _stage == CallStage.connected) {
        setState(() => _elapsed += const Duration(seconds: 1));
      }
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  String get _timer {
    final m = _elapsed.inMinutes.toString().padLeft(2, '0');
    final s = (_elapsed.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  String get _kindLabel => _kind == CallKind.video ? tr('Video call') : tr('Voice call');

  String get _statusLine {
    final override = widget.statusOverride;
    if (override != null && override.isNotEmpty && _stage != CallStage.ended) return override;
    return _stageLine;
  }

  String get _stageLine => switch (_stage) {
        CallStage.incoming => '$_kindLabel · ${tr('Incoming')}',
        CallStage.outgoing => '$_kindLabel · ${tr('Calling…')}',
        CallStage.connected => _timer,
        /* a call that lost its connection for good says that, not the ordinary end: the person on
           the phone needs to know whether they hung up or the network did */
        CallStage.ended => callDropped.value ? 'انقطعت المكالمة' : tr('Call ended'),
      };

  void _toggleCamera() {
    setState(() {
      _cameraOn = !_cameraOn;
      if (_cameraOn) _kind = CallKind.video;
    });
    widget.onCamera?.call(_cameraOn);
  }

  /* ---------------- the small window ---------------- */

  Size _pipSize(double width) {
    /* the web clamps the small window between 84 and 132 wide and lets it take the shape of the
       picture inside; the engine does not tell this screen the picture's shape, so it keeps a
       portrait window inside that range */
    final w = (width * 0.26).clamp(84.0, 132.0);
    return Size(w, w * 4 / 3);
  }

  Offset _cornerAt(int corner, Size area, Size pip) {
    final maxX = (area.width - pip.width - _margin).clamp(_margin, double.infinity);
    final maxY = (area.height - pip.height - _margin).clamp(_margin, double.infinity);
    final left = corner == 0 || corner == 2 ? _margin : maxX;
    final top = corner < 2 ? _margin : maxY;
    return Offset(left, top);
  }

  Offset _clampPip(Offset at, Size area, Size pip) {
    final maxX = (area.width - pip.width - _margin).clamp(_margin, double.infinity);
    final maxY = (area.height - pip.height - _margin).clamp(_margin, double.infinity);
    return Offset(at.dx.clamp(_margin, maxX), at.dy.clamp(_margin, maxY));
  }

  int _nearestCorner(Offset at, Size area, Size pip) {
    var best = 0;
    var bestDistance = double.infinity;
    for (var c = 0; c < 4; c++) {
      final d = (at - _cornerAt(c, area, pip)).distanceSquared;
      if (d < bestDistance) {
        bestDistance = d;
        best = c;
      }
    }
    return best;
  }

  @override
  Widget build(BuildContext context) {
    final showVideo = _kind == CallKind.video && _stage == CallStage.connected;
    final remote = showVideo ? widget.remoteBuilder?.call() : null;
    final local = showVideo ? widget.localBuilder?.call() : null;

    return Scaffold(
      backgroundColor: const Color(0xFF0B0C0E),
      body: SafeArea(
        /* the line the phone is read from: transport, room, uid, peer, canvas uid. It is on the
           screen itself, not behind a panel, so a screenshot answers everything at once. */
        child: Stack(children: [
          _body(remote, local, showVideo),
          if ((widget.diagnostics ?? '').isNotEmpty)
            Positioned(
              top: 4,
              left: 8,
              right: 8,
              child: IgnorePointer(
                child: Text(
                  widget.diagnostics!,
                  key: const ValueKey('call_diagnostics_line'),
                  textAlign: TextAlign.center,
                  /* the line carries both app ids in full: two 32-character ids do not fit in two
                     lines, and a shortened id is what hides the difference being looked for */
                  maxLines: 12,
                  overflow: TextOverflow.ellipsis,
                  textDirection: ui.TextDirection.ltr,
                  style: const TextStyle(
                      color: Color(0xCCFFFFFF),
                      fontSize: 8,
                      height: 1.25,
                      fontFamily: 'monospace'),
                ),
              ),
            ),
        ]),
      ),
    );
  }

  Widget _body(Widget? remote, Widget? local, bool showVideo) {
    return Column(children: [
      /* the picture and the small window live in the space above the bottom stack, so the
         window can never be dragged over the name or the buttons */
      Expanded(
        child: showVideo
            ? _videoArea(remote, local)
            : _person(showIdent: _stage != CallStage.connected),
      ),
      if (_controlsShown || _stage != CallStage.connected) _bottomStack(),
    ]);
  }

  /// The other person filling the window, with the person's own picture in the small window.
  Widget _videoArea(Widget? remote, Widget? local) {
    return LayoutBuilder(builder: (context, constraints) {
      final area = Size(constraints.maxWidth, constraints.maxHeight);
      final pip = _pipSize(area.width);
      final at = _dragAt ?? _cornerAt(_corner, area, pip);
      final big = _swapped ? (local ?? remote) : remote;
      final small = _swapped ? remote : local;

      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        /* tapping the picture hides the controls, tapping again brings them back: a video call
           should be the person's face, not a wall of buttons */
        onTap: () => setState(() => _controlsShown = !_controlsShown),
        child: Stack(children: [
          Positioned.fill(
            child: Container(
              key: const ValueKey('call_remote'),
              color: Colors.black,
              child: big == null
                  ? _avatar(size: 96)
                  : Stack(fit: StackFit.expand, children: [
                      SizedBox.expand(child: big),
                      /* joined, but no picture yet: their camera is off, or the first frame has
                         not arrived. The person's name and picture say the call is alive. */
                      if (!_swapped && !widget.remoteVideoLive)
                        ColoredBox(
                          key: const ValueKey('call_remote_off'),
                          color: const Color(0xFF0B0C0E),
                          child: Center(
                            child: Column(mainAxisSize: MainAxisSize.min, children: [
                              _avatar(size: 96),
                              const SizedBox(height: 12),
                              Text(widget.peerName,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 18,
                                      fontWeight: FontWeight.w600)),
                              const SizedBox(height: 4),
                              Text(tr('Camera off'),
                                  style: const TextStyle(color: Colors.white70, fontSize: 13)),
                            ]),
                          ),
                        ),
                    ]),
            ),
          ),
          if (small != null)
            AnimatedPositioned(
              duration: _dragging ? Duration.zero : const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              left: at.dx,
              top: at.dy,
              width: pip.width,
              height: pip.height,
              child: GestureDetector(
                onTap: () => setState(() => _swapped = !_swapped),
                onPanStart: (_) {
                  _dragFrom = at;
                  _dragBy = Offset.zero;
                  _dragging = false;
                },
                onPanUpdate: (d) {
                  _dragBy += d.delta;
                  if (!_dragging && _dragBy.distance < _dragSlack) return;
                  setState(() {
                    _dragging = true;
                    _dragAt = _clampPip(_dragFrom + _dragBy, area, pip);
                  });
                },
                onPanEnd: (_) {
                  if (!_dragging) return;
                  final from = _dragAt ?? _dragFrom;
                  setState(() {
                    _corner = _nearestCorner(from, area, pip);
                    _dragAt = null;
                    _dragging = false;
                  });
                },
                child: Container(
                  key: const ValueKey('call_local_preview'),
                  decoration: BoxDecoration(
                    color: Colors.black54,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.white24),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: small,
                ),
              ),
            ),
        ]),
      );
    });
  }

  /// An audio call, or a video call before it connects: the person, and while it is still ringing
  /// their name and the state. Once connected the name and the timer live in the bottom stack, so
  /// drawing them here as well would print them twice.
  Widget _person({required bool showIdent}) {
    return Center(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        _avatar(size: 112),
        if (showIdent) ...[
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Text(widget.peerName,
                key: const ValueKey('call_peer_name'),
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    color: Colors.white, fontSize: 24, fontWeight: FontWeight.w700)),
          ),
          const SizedBox(height: 6),
          Text(_statusLine,
              key: const ValueKey('call_status'),
              style: const TextStyle(color: Colors.white70, fontSize: 15)),
          _diagnostics(),
        ],
      ]),
    );
  }

  /// What this call actually did, on the phone itself.
  ///
  /// The screen used to say "connected" on the strength of the site's call row being answered,
  /// which is a fact about a poll and not about the media. These are the numbers that tell a
  /// working call from a silent one: whether the offer went out, whether an answer came back, how
  /// many candidates each side gathered, what the two connection states say, and which pair was
  /// picked. The whole record is one line that can be copied off the phone and sent as it is.
  Widget _diagnostics() {
    return ValueListenableBuilder<CallDiagnostic>(
      valueListenable: callDiagnostic,
      builder: (context, diag, _) {
        return ValueListenableBuilder<List<String>>(
          valueListenable: callDiagnostics,
          builder: (context, lines, __) {
            if (lines.isEmpty && diag.callId.isEmpty) return const SizedBox.shrink();
            return Theme(
              data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                key: const ValueKey('call_diagnostics'),
                tilePadding: const EdgeInsets.symmetric(horizontal: 24),
                childrenPadding: const EdgeInsets.only(bottom: 8),
                title: const Text('التفاصيل',
                    style: TextStyle(color: Colors.white70, fontSize: 13)),
                /* the rows scroll inside a fixed height: the panel is drawn in the middle of the
                   call screen, and twelve numbers plus the log would push the name off the top */
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 300),
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                  for (final row in diag.rows)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 1),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: 132,
                            child: Text(row.$1,
                                textDirection: ui.TextDirection.ltr,
                                style: const TextStyle(color: Colors.white38, fontSize: 11)),
                          ),
                          Expanded(
                            child: Text(row.$2,
                                textDirection: ui.TextDirection.ltr,
                                style: const TextStyle(color: Colors.white, fontSize: 11)),
                          ),
                        ],
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: TextButton.icon(
                      key: const ValueKey('call_diagnostics_copy'),
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: callDiagnostic.value.summary));
                        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                          const SnackBar(content: Text('تم نسخ التفاصيل'), duration: Duration(seconds: 2)),
                        );
                      },
                      icon: const Icon(Icons.copy, size: 16, color: Colors.white70),
                      label: const Text('انسخ السطر',
                          style: TextStyle(color: Colors.white70, fontSize: 12)),
                    ),
                  ),
                  /* the log is read off a screenshot: it is set larger than the labels and in
                     one colour, so a photo of the phone still carries the room and the uids */
                  for (final line in lines)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 3),
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: Text(line,
                            textDirection: ui.TextDirection.ltr,
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 14,
                                height: 1.3,
                                fontWeight: FontWeight.w600)),
                      ),
                    ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  /// The other person, with the site's own picture. The chat hands over a site-relative path, so it
  /// is made absolute here; when there is no picture at all the initials say who it is rather than a
  /// grey stranger, because a call is the one screen where the name has to be visible.
  Widget _avatar({double size = 56}) {
    final url = widget.peerAvatar.trim().isEmpty ? '' : absoluteImageUrl(widget.peerAvatar);
    final initials = widget.peerName.trim().isEmpty
        ? ''
        : widget.peerName.trim().split(RegExp(r'\s+')).take(2).map((w) => w.characters.first).join();
    return CircleAvatar(
      key: const ValueKey('call_avatar'),
      radius: size / 2,
      backgroundColor: const Color(0xFF3B4A6B),
      backgroundImage: url.isEmpty ? null : NetworkImage(url),
      child: url.isNotEmpty
          ? null
          : initials.isNotEmpty
              ? Text(initials,
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: size * 0.34,
                      fontWeight: FontWeight.w700))
              : Icon(Icons.person, size: size * 0.5, color: Colors.white54),
    );
  }

  /// Name, tick and timer, then the controls: where the web puts them, and out of the small
  /// window's reach by sitting outside the area it can move in.
  Widget _bottomStack() {
    final connected = _stage == CallStage.connected;
    return Container(
      key: const ValueKey('call_bottom'),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
      decoration: connected && _kind == CallKind.video
          ? const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Colors.transparent, Color(0xCC000000)],
              ),
            )
          : null,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        if (connected) ...[
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Flexible(
              child: Text(widget.peerName,
                  key: const ValueKey('call_peer_name'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      color: Colors.white, fontSize: 22, fontWeight: FontWeight.w700)),
            ),
            if (widget.peerVerified) ...[
              const SizedBox(width: 6),
              const VerifiedMarks(verified: true, size: 16),
            ],
          ]),
          const SizedBox(height: 2),
          Text(_timer,
              key: const ValueKey('call_status'),
              style: const TextStyle(color: Colors.white70, fontSize: 14)),
          const SizedBox(height: 18),
        ],
        if (_stage == CallStage.incoming)
          Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
            _bigControl(
              key: 'call_decline',
              icon: Icons.call_end,
              label: tr('Decline'),
              color: const Color(0xFFE53935),
              onTap: widget.onDecline,
            ),
            _bigControl(
              key: 'call_accept',
              icon: _kind == CallKind.video ? Icons.videocam : Icons.call,
              label: tr('Accept'),
              color: const Color(0xFF2E7D32),
              onTap: widget.onAccept,
            ),
          ]),
        /* the looks, on the call itself: four chips, the same names the live studio uses. They
           were in the engine and nowhere on this screen, which is what he reported. */
        if (_stage == CallStage.connected && widget.onLook != null && _kind == CallKind.video)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(mainAxisSize: MainAxisSize.min, children: [
              for (final l in const [
                ('', 'بدون'),
                ('soft', 'ناعم'),
                ('strong', 'ناعم قوي'),
                ('bright', 'إشراق'),
              ])
                Padding(
                  padding: const EdgeInsetsDirectional.only(start: 6),
                  child: GestureDetector(
                    key: ValueKey('call_look_${l.$1.isEmpty ? 'none' : l.$1}'),
                    onTap: () {
                      setState(() => _look = l.$1);
                      widget.onLook!(l.$1);
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 9),
                      decoration: BoxDecoration(
                        color: _look == l.$1
                            ? const Color(0xFF2E7D32)
                            : Colors.black.withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(l.$2,
                          style: const TextStyle(
                              color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w700)),
                    ),
                  ),
                ),
            ])),
          ),
        if (_stage == CallStage.outgoing || _stage == CallStage.connected)
          /* the controls are sized for a modern phone; on a 320 wide one they scale down together
             instead of overflowing, which is what a fixed row of five did */
          FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(mainAxisSize: MainAxisSize.min, children: [
            _roundControl(
              key: 'call_mute',
              icon: _muted ? Icons.mic_off : Icons.mic,
              label: _muted ? tr('Unmute') : tr('Mute'),
              active: _muted,
              onTap: () {
                setState(() => _muted = !_muted);
                widget.onMute?.call(_muted);
              },
            ),
            _roundControl(
              key: 'call_camera',
              icon: _cameraOn ? Icons.videocam : Icons.videocam_off,
              label: _cameraOn ? tr('Camera off') : tr('Camera'),
              active: _cameraOn,
              onTap: _toggleCamera,
            ),
            _roundControl(
              key: 'call_speaker',
              icon: _speaker ? Icons.volume_up : Icons.volume_down,
              label: tr('Speaker'),
              active: _speaker,
              onTap: () {
                setState(() => _speaker = !_speaker);
                widget.onSpeaker?.call(_speaker);
              },
            ),
            if (widget.onGift != null)
              _roundControl(
                key: 'call_gift',
                icon: Icons.card_giftcard,
                label: tr('Gift'),
                onTap: widget.onGift,
              ),
            if (_cameraOn)
              _roundControl(
                key: 'call_flip',
                icon: Icons.cameraswitch,
                label: tr('Flip'),
                onTap: widget.onFlipCamera,
              ),
            /* the end control sits at the end of the row, in red, where a thumb expects it */
            _roundControl(
              key: 'call_end',
              icon: Icons.call_end,
              label: tr('End'),
              color: const Color(0xFFE53935),
              size: 70,
              onTap: widget.onHangUp,
            ),
          ])),
        if (_stage == CallStage.connected && widget.onMinimise != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: TextButton(
              key: const ValueKey('call_minimise'),
              onPressed: widget.onMinimise,
              child: Text(tr('Minimise'), style: const TextStyle(color: Colors.white70)),
            ),
          ),
        if (_stage == CallStage.ended)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: FilledButton.tonal(
              key: const ValueKey('call_close'),
              onPressed: () => Navigator.of(context).maybePop(),
              child: Text(tr('Close')),
            ),
          ),
      ]),
    );
  }

  Widget _bigControl({
    required String key,
    required IconData icon,
    required String label,
    required Color color,
    VoidCallback? onTap,
  }) =>
      Column(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(
          width: 76,
          height: 76,
          child: Material(
            color: color,
            shape: const CircleBorder(),
            child: InkWell(
              key: ValueKey(key),
              customBorder: const CircleBorder(),
              onTap: onTap,
              child: Icon(icon, color: Colors.white, size: 32),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(label, style: const TextStyle(color: Colors.white, fontSize: 13)),
      ]);

  /// An icon-only round control, like the web's: six of them plus the red end button have to fit
  /// across a phone, and the label lives in the tooltip where it does not push the row apart.
  Widget _roundControl({
    required String key,
    required IconData icon,
    required String label,
    VoidCallback? onTap,
    bool active = false,
    Color? color,
    double size = 58,
  }) =>
      Tooltip(
        message: label,
        child: SizedBox(
          width: size,
          height: size,
          child: Material(
            color: color ?? (active ? Colors.white : const Color(0xFF26282C)),
            shape: const CircleBorder(),
            child: InkWell(
              key: ValueKey(key),
              customBorder: const CircleBorder(),
              onTap: onTap,
              child: Icon(icon, color: active ? Colors.black : Colors.white, size: size * 0.46),
            ),
          ),
        ),
      );
}
