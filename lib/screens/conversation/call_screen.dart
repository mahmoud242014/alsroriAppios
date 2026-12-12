import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

/// Where a call is in its life. One screen draws all of them, so the person never sees a dialog
/// pretending to be a call.
enum CallStage { outgoing, incoming, connected, ended }

/// Whether the call carries video. An audio call that turns on the camera becomes [video] without
/// leaving the screen.
enum CallKind { audio, video }

/// A full-screen call: ringing out, ringing in, connected, ended, audio or video.
///
/// The media is injected through [remoteBuilder] and [localBuilder] so the RTC SDK plugs in later
/// without this layout changing. Everything here is layout and state, which is what makes it
/// testable without a device.
class CallScreen extends StatefulWidget {
  final String peerName;
  final String peerAvatar;
  final CallKind kind;
  final CallStage stage;

  /// Called when the person answers, declines, hangs up, mutes, switches the speaker, turns the
  /// camera on or off, flips the camera, or asks to minimise the call.
  final VoidCallback? onAccept;
  final VoidCallback? onDecline;
  final VoidCallback? onHangUp;
  final void Function(bool muted)? onMute;
  final void Function(bool speaker)? onSpeaker;
  final void Function(bool on)? onCamera;
  final VoidCallback? onFlipCamera;
  final VoidCallback? onMinimise;

  /// The other side's video. Null until the SDK is in.
  final Widget Function()? remoteBuilder;

  /// The local preview, drawn as a small draggable corner picture inside the call surface.
  final Widget Function()? localBuilder;

  /// The state the engine actually starts in, so the buttons tell the truth from the first frame:
  /// a video call comes up with the speaker and the camera on, a voice call with neither.
  final bool initialSpeaker;
  final bool initialCameraOn;

  const CallScreen({
    super.key,
    required this.peerName,
    required this.peerAvatar,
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
    this.remoteBuilder,
    this.localBuilder,
    this.initialSpeaker = false,
    this.initialCameraOn = false,
  });

  @override
  State<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends State<CallScreen> {
  late CallKind _kind = widget.kind;
  late CallStage _stage = widget.stage;
  bool _muted = false;
  bool _speaker = false;
  bool _cameraOn = false;
  bool _controlsShown = true;
  Duration _elapsed = Duration.zero;
  Timer? _ticker;
  Offset _previewAt = const Offset(0.72, 0.08);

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

  String get _statusLine => switch (_stage) {
        CallStage.incoming => '$_kindLabel · ${tr('Incoming')}',
        CallStage.outgoing => '$_kindLabel · ${tr('Calling…')}',
        CallStage.connected => _timer,
        CallStage.ended => tr('Call ended'),
      };

  void _toggleCamera() {
    setState(() {
      _cameraOn = !_cameraOn;
      if (_cameraOn) _kind = CallKind.video;
    });
    widget.onCamera?.call(_cameraOn);
  }

  @override
  Widget build(BuildContext context) {
    final showVideo = _kind == CallKind.video && _stage == CallStage.connected;
    return Scaffold(
      backgroundColor: const Color(0xFF0B0C0E),
      body: SafeArea(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          /* tapping the picture hides the controls, tapping again brings them back: a video call
             should be the person's face, not a wall of buttons */
          onTap: showVideo ? () => setState(() => _controlsShown = !_controlsShown) : null,
          child: Stack(fit: StackFit.expand, children: [
            if (showVideo)
              Positioned.fill(
                child: Container(
                  key: const ValueKey('call_remote'),
                  color: Colors.black,
                  child: widget.remoteBuilder?.call() ??
                      const Center(child: Icon(Icons.person, color: Colors.white24, size: 96)),
                ),
              ),
            if (showVideo && widget.localBuilder != null)
              Positioned(
                left: 12,
                top: 12 + _previewAt.dy * 40,
                child: GestureDetector(
                  onPanUpdate: (d) => setState(() {
                    _previewAt = Offset(
                      (_previewAt.dx + d.delta.dx / 300).clamp(0.0, 1.0),
                      (_previewAt.dy + d.delta.dy / 300).clamp(0.0, 1.0),
                    );
                  }),
                  child: Container(
                    key: const ValueKey('call_local_preview'),
                    width: 108,
                    height: 160,
                    decoration: BoxDecoration(
                      color: Colors.black54,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.white24),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: widget.localBuilder!(),
                  ),
                ),
              ),
            /* the person, their name and the state: always visible on an audio call, and over the
               picture with a scrim on a video call */
            if (!showVideo || _controlsShown)
              Positioned.fill(
                child: IgnorePointer(
                  ignoring: false,
                  child: Column(children: [
                    const Spacer(flex: 2),
                    CircleAvatar(
                      key: const ValueKey('call_avatar'),
                      radius: 56,
                      backgroundImage:
                          widget.peerAvatar.isEmpty ? null : NetworkImage(widget.peerAvatar),
                      child: widget.peerAvatar.isEmpty
                          ? const Icon(Icons.person, size: 56, color: Colors.white54)
                          : null,
                    ),
                    const SizedBox(height: 16),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: Text(widget.peerName,
                          key: const ValueKey('call_peer_name'),
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w700)),
                    ),
                    const SizedBox(height: 6),
                    Text(_statusLine,
                        key: const ValueKey('call_status'),
                        style: const TextStyle(color: Colors.white70, fontSize: 14)),
                    const Spacer(flex: 3),
                  ]),
                ),
              ),
            if (_stage == CallStage.incoming && _controlsShown)
              Positioned(
                left: 0,
                right: 0,
                bottom: 28,
                child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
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
              ),
            if ((_stage == CallStage.outgoing || _stage == CallStage.connected) && _controlsShown)
              Positioned(
                left: 0,
                right: 0,
                bottom: 24,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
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
                      key: 'call_speaker',
                      icon: _speaker ? Icons.volume_up : Icons.volume_down,
                      label: tr('Speaker'),
                      active: _speaker,
                      onTap: () {
                        setState(() => _speaker = !_speaker);
                        widget.onSpeaker?.call(_speaker);
                      },
                    ),
                    _roundControl(
                      key: 'call_camera',
                      icon: _cameraOn ? Icons.videocam : Icons.videocam_off,
                      label: _cameraOn ? tr('Camera off') : tr('Camera'),
                      active: _cameraOn,
                      onTap: _toggleCamera,
                    ),
                    if (_cameraOn)
                      _roundControl(
                        key: 'call_flip',
                        icon: Icons.cameraswitch,
                        label: tr('Flip'),
                        onTap: widget.onFlipCamera,
                      ),
                  ]),
                  const SizedBox(height: 18),
                  /* the end control sits apart from the rest, in red, where a thumb expects it */
                  _roundControl(
                    key: 'call_end',
                    icon: Icons.call_end,
                    label: tr('End'),
                    color: const Color(0xFFE53935),
                    size: 64,
                    onTap: widget.onHangUp,
                  ),
                  if (widget.onMinimise != null)
                    TextButton(
                      key: const ValueKey('call_minimise'),
                      onPressed: widget.onMinimise,
                      child: Text(tr('Minimise'), style: const TextStyle(color: Colors.white70)),
                    ),
                ]),
              ),
            if (_stage == CallStage.ended)
              Positioned(
                left: 0,
                right: 0,
                bottom: 32,
                child: Center(
                  child: FilledButton.tonal(
                    key: const ValueKey('call_close'),
                    onPressed: () => Navigator.of(context).maybePop(),
                    child: Text(tr('Close')),
                  ),
                ),
              ),
          ]),
        ),
      ),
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

  Widget _roundControl({
    required String key,
    required IconData icon,
    required String label,
    VoidCallback? onTap,
    bool active = false,
    Color? color,
    double size = 56,
  }) =>
      Column(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(
          width: size,
          height: size,
          child: Material(
            color: color ?? (active ? Colors.white : const Color(0xFF26282C)),
            shape: const CircleBorder(),
            child: InkWell(
              key: ValueKey(key),
              customBorder: const CircleBorder(),
              onTap: onTap,
              child: Icon(icon, color: active ? Colors.black : Colors.white, size: size * 0.45),
            ),
          ),
        ),
        const SizedBox(height: 6),
        SizedBox(
          width: 84,
          child: Text(label,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white70, fontSize: 11)),
        ),
      ]);
}
