import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../utilities/call_api.dart';
import '../../utilities/frame_probe.dart';
import '../../utilities/call_engine.dart';
import 'call_screen.dart';

/// A call that is actually happening: it asks the site to create the call, joins the room the site
/// answers with, and turns the site's own state into the stages [CallScreen] draws.
///
/// The caller polls chat/calls/status for the answer; the callee joins straight away, because a
/// ringing call on their side already came from the site's ringing list. Nothing here invents a
/// state: if the site says declined, the screen says ended.
class CallFlowScreen extends StatefulWidget {
  final String peerName;
  final String peerAvatar;
  final bool video;
  final String selfUid;

  /// The call the site already created, when this side is answering one.
  final CallTicket? ticket;

  /// The user id to call, when this side is starting one.
  final String? peerUserId;

  /// True when this phone is being called: it rings first, and nothing joins until he accepts.
  final bool incoming;

  const CallFlowScreen({
    super.key,
    required this.peerName,
    required this.peerAvatar,
    required this.video,
    required this.selfUid,
    this.ticket,
    this.peerUserId,
    this.incoming = false,
  });

  @override
  State<CallFlowScreen> createState() => _CallFlowScreenState();
}

class _CallFlowScreenState extends State<CallFlowScreen> {
  CallStage _stage = CallStage.outgoing;
  CallSession? _session;
  CallTicket? _ticket;
  Timer? _poll;
  /// The peer arriving is the one event nothing else reports: without this the screen keeps the
  /// placeholder it drew before the other side was in the room, for the whole call.
  ValueListenable<bool>? _remoteWatch;
  String? _error;
  bool _video = false;

  @override
  void initState() {
    super.initState();
    _video = widget.video;
    _ticket = widget.ticket;
    if (widget.incoming) {
      /* being called: ring, and wait for the accept before touching the engine */
      _stage = CallStage.incoming;
    } else if (_ticket != null) {
      _joinAndConnect();
    } else {
      _create();
    }
  }

  @override
  void dispose() {
    /* Leaving the screen any other way than the end button - a system back, a route replacement -
       still has to end the call: otherwise the engine and the heartbeat keep running until the
       site times the row out. */
    if (_stage != CallStage.ended) {
      final s = _session;
      if (s != null) unawaited(s.hangUp());
    }
    _poll?.cancel();
    _remoteWatch?.removeListener(_onRemoteChanged);
    _remoteWatch = null;
    super.dispose();
  }

  void _watchRemote(CallEngine? engine) {
    _remoteWatch?.removeListener(_onRemoteChanged);
    _remoteWatch = engine?.remotePresent;
    _remoteWatch?.addListener(_onRemoteChanged);
  }

  void _onRemoteChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _create() async {
    try {
      final t = await createCall(
        userId: widget.peerUserId ?? '',
        video: widget.video,
        uidFallback: widget.selfUid,
      );
      if (!mounted) return;
      if (t == null) {
        setState(() => _error = tr('Could not start the call'));
        return;
      }
      _ticket = t;
      _video = t.isVideo;
      await _join();
      _watchForAnswer();
    } on CallRefused catch (e) {
      /* the site's own words: caller_busy and the balance refusal both arrive this way */
      if (mounted) setState(() => _error = e.message.isEmpty ? tr('Could not start the call') : e.message);
    } catch (_) {
      if (mounted) setState(() => _error = tr('Could not start the call'));
    }
  }

  Future<void> _joinAndConnect() async {
    await _join();
    _watchForAnswer();
  }

  Future<void> _join() async {
    final t = _ticket;
    if (t == null) return;
    if (!t.isUsable) {
      /* the site has not sent the app id yet: say so instead of showing a call that cannot connect */
      setState(() => _error = tr('Calls are not ready on the site yet'));
      return;
    }
    final s = CallSession(ticket: t, selfUid: widget.selfUid);
    _session = s;
    try {
      await s.join();
      /* the engine exists from here on: listen for the peer, and redraw once in case they were
         already in the room before the listener went on */
      _watchRemote(s.engine);
      if (mounted) setState(() => _stage = CallStage.outgoing);
    } catch (_) {
      /* the engine may have half-joined before it failed: stop it rather than leave it running
         behind an error screen */
      _watchRemote(null);
      await s.hangUp(notifySite: false);
      if (mounted) setState(() => _error = tr('Could not connect the call'));
    }
  }

  void _watchForAnswer() {
    final t = _ticket;
    if (t == null) return;
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(seconds: 2), (timer) async {
      if (!mounted) return timer.cancel();
      try {
        final s = await callStatus(t.callId, uidFallback: widget.selfUid);
        if (!mounted) return timer.cancel();
        if (s.isAnswered) {
          timer.cancel();
          setState(() => _stage = CallStage.connected);
        } else if (s.isOver) {
          timer.cancel();
          setState(() => _stage = CallStage.ended);
          _session?.hangUp(notifySite: false);
          await Future<void>.delayed(const Duration(seconds: 2));
          if (mounted) Navigator.of(context).maybePop();
        }
      } catch (_) {
        /* a failed poll is not proof the call ended; keep watching */
      }
    });
  }

  /// The callee picked up: the site answers with this side's own room and token, and only then
  /// does the engine join.
  Future<void> _accept() async {
    final t = _ticket;
    if (t == null) return;
    try {
      final answered = await answerCall(t.callId, uidFallback: widget.selfUid);
      if (!mounted) return;
      final ticket = answered ?? t;
      _ticket = ticket;
      _video = ticket.isVideo;
      await _join();
      if (mounted) setState(() => _stage = CallStage.connected);
    } on CallRefused catch (e) {
      if (mounted) setState(() => _error = e.message.isEmpty ? tr('Could not answer the call') : e.message);
    } catch (_) {
      if (mounted) setState(() => _error = tr('Could not answer the call'));
    }
  }

  Future<void> _decline() async {
    final t = _ticket;
    if (t != null) {
      try {
        await declineCall(t.callId);
      } catch (_) {
        /* declining locally still has to close the screen */
      }
    }
    /* mark the call closed and let that land in a frame before popping: the pop must not
       read as abandoning a live call */
    if (mounted) setState(() => _stage = CallStage.ended);
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) Navigator.of(context).maybePop();
  }

  Future<void> _hangUp() async {
    _poll?.cancel();
    await _session?.hangUp();
    if (!mounted) return;
    setState(() => _stage = CallStage.ended);
    await Future<void>.delayed(const Duration(seconds: 1));
    if (mounted) Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(_error!,
                    key: const Key('call_error'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 16)),
                const SizedBox(height: 16),
                TextButton(
                  key: const Key('call_error_close'),
                  onPressed: () => Navigator.of(context).maybePop(),
                  child: Text(tr('Close'), style: const TextStyle(color: Colors.white70)),
                ),
              ]),
            ),
          ),
        ),
      );
    }
    final engine = _session?.engine;
    final screen = PopScope(
      /* a back gesture ends the call the same way the red button does, instead of leaving it
         running behind the chat screen */
      canPop: _stage == CallStage.ended,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _hangUp();
      },
      child: CallScreen(
      peerName: widget.peerName,
      peerAvatar: widget.peerAvatar,
      kind: _video ? CallKind.video : CallKind.audio,
      stage: _stage,
      onHangUp: _hangUp,
      onDecline: widget.incoming ? _decline : _hangUp,
      onAccept: widget.incoming ? _accept : () {},
      onMute: (v) => _session?.setMuted(v),
      onSpeaker: (v) => _session?.setSpeaker(v),
      onCamera: (on) {
        if (on && !_video) setState(() => _video = true);
        _session?.setCameraOn(on);
      },
      onFlipCamera: () => _session?.flipCamera(),
      initialSpeaker: _session?.speaker ?? _video,
      initialCameraOn: _video,
      remoteBuilder: engine == null ? null : () => engine.remoteView() ?? const SizedBox.shrink(),
      localBuilder: engine == null ? null : () => engine.localView() ?? const SizedBox.shrink(),
      ),
    );
    if (!frameProbeBuild) return screen;
    return Stack(children: [
      screen,
      const Positioned(left: 8, bottom: 8, child: FrameProbeBadge()),
    ]);
  }
}

/// Starts a call from a chat: asks the site, then opens the full-screen call. Refusals are shown in
/// the site's own words, because "busy" and "recharge" mean different things to the person tapping.
Future<void> startChatCall(
  BuildContext context, {
  required String peerUserId,
  required String peerName,
  required String peerAvatar,
  required String selfUid,
  required bool video,
}) async {
  try {
    final t = await createCall(userId: peerUserId, video: video, uidFallback: selfUid);
    if (!context.mounted) return;
    if (t == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Could not start the call'))));
      return;
    }
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => CallFlowScreen(
        peerName: peerName,
        peerAvatar: peerAvatar,
        video: t.isVideo,
        selfUid: selfUid,
        ticket: t,
      ),
    ));
  } on CallRefused catch (e) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message.isEmpty ? tr('Could not start the call') : e.message)));
  } catch (_) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Could not start the call'))));
  }
}
