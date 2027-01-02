import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../utilities/gift_sound.dart';
import 'package:permission_handler/permission_handler.dart' show openAppSettings;

import '../../utilities/call_api.dart';
import '../../utilities/call_diag.dart';
import '../../utilities/call_ring.dart';
import '../../utilities/call_gift_route.dart';
import '../../utilities/frame_probe.dart';
import '../../utilities/call_diagnostics.dart';
import '../../utilities/call_socket_engine.dart' show SocketCallEngine, noteCallDiagnostic;
import '../../common/config.dart' show callDiagnostics;
import '../../utilities/call_engine.dart';
import '../feed/money_gifts.dart' show SendGiftSheet;
import '../../widgets/gift_overlay.dart' show GiftOverlay, GiftOverlayController;
import '../../utilities/live_gifts.dart' show LiveGiftEvent, resolveGiftSound;
import 'call_gift_sheet.dart';
import 'call_screen.dart';
import '../../widgets/tab_navigator.dart' show MediaPageRoute;

/// A call that is actually happening: it asks the site to create the call, joins the room the site
/// answers with, and turns the site's own state into the stages [CallScreen] draws.
///
/// The caller polls chat/calls/status for the answer; the callee joins straight away, because a
/// ringing call on their side already came from the site's ringing list. Nothing here invents a
/// state: if the site says declined, the screen says ended.
class CallFlowScreen extends StatefulWidget {
  final String peerName;
  final String peerAvatar;

  /// The other person's verified tick, when the chat already knew it. Unknown draws nothing.
  final bool peerVerified;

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
    this.peerVerified = false,
    required this.video,
    required this.selfUid,
    this.ticket,
    this.peerUserId,
    this.incoming = false,
  });

  @override
  State<CallFlowScreen> createState() => _CallFlowScreenState();
}

class _CallFlowScreenState extends State<CallFlowScreen> with WidgetsBindingObserver {
  CallStage _stage = CallStage.outgoing;
  CallSession? _session;
  CallTicket? _ticket;

  /// True only when the server answered that it has the dedicated call gift route.
  bool _callGiftRoute = false;
  Timer? _poll;

  /// The six-second verdict on the SDK's connection, cancelled when the screen goes.
  Timer? _connTimer;
  /// The peer arriving is the one event nothing else reports: without this the screen keeps the
  /// placeholder it drew before the other side was in the room, for the whole call.
  ValueListenable<bool>? _remoteWatch;
  String? _error;
  bool _mediaError = false;

  /// Set when the site says the call was answered but the media never came up. The screen keeps
  /// drawing (the details panel is the whole point) and the status line says what happened.
  String? _statusOverride;
  bool _video = false;

  /// The kind the site's own row says this call is. The camera toggle changes [_video] for the
  /// media, never this: a call created as audio and then shown with the camera on was labelled a
  /// video call while the site's row said `is_video_call = 0`.
  bool _serverVideo = false;
  /// Closing a call is idempotent: the button, a back gesture, the app going to the background and
  /// the route going away can all land on the same call, and the site must hear it once.
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    /* the app going to the background has to end the call on the server, not only on this screen:
       otherwise the other side keeps ringing or keeps the call up until the site times the row out */
    WidgetsBinding.instance.addObserver(this);
    _video = widget.video;
    /* until the site answers, the kind is what the caller asked for */
    _serverVideo = widget.video;
    _ticket = widget.ticket;
    /* The dedicated call gift route is used only when the server says it has it. Until that answer
       lands - or if it never does - the gift button keeps exactly the sheet it has today. */
    unawaited(CallGiftRoute.dedicated().then((has) {
      if (mounted && has) setState(() => _callGiftRoute = true);
    }));
    if (widget.incoming) {
      /* being called: ring, and wait for the accept before touching the engine */
      _stage = CallStage.incoming;
      unawaited(startCallRing());
    } else if (_ticket != null) {
      _joinAndConnect();
    } else {
      _create();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _connTimer?.cancel();
    _gifts.dispose();
    /* Leaving the screen any other way than the end button - a system back, a route replacement -
       still has to end the call: otherwise the engine and the heartbeat keep running until the
       site times the row out. */
    unawaited(stopCallRing());
    if (_stage != CallStage.ended) {
      final s = _session;
      if (s != null) {
        unawaited(s.hangUp());
      } else if (_stage == CallStage.incoming && _ticket != null) {
        /* a ring this screen never joined: the caller is still ringing, so close the row instead of
           only closing the screen */
        unawaited(_decline());
      }
    }
    _poll?.cancel();
    _remoteWatch?.removeListener(_onRemoteChanged);
    _remoteWatch = null;
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    /* paused/hidden, never inactive: inactive fires for the control centre, the iOS call banner, a
       permission dialog and the accept transition, and ending a call there would drop live calls */
    if (state != AppLifecycleState.paused && state != AppLifecycleState.hidden) return;
    if (_stage == CallStage.ended) return;
    final s = _session;
    /* a ring with no session is left alone on purpose: he can still answer it from the
       notification, and the site closes an unanswered row itself */
    if (s != null) unawaited(s.hangUp());
  }

  void _watchRemote(CallEngine? engine) {
    _remoteWatch?.removeListener(_onRemoteChanged);
    _remoteWatch = engine?.remotePresent;
    _remoteWatch?.addListener(_onRemoteChanged);
    /* the peer's picture arriving is a second event, later than their joining: the window has to be
       redrawn when it lands, or the person stays a black rectangle on a working call */
    _remoteVideoWatch?.removeListener(_onRemoteChanged);
    _remoteVideoWatch = engine?.remoteVideoLive;
    _remoteVideoWatch?.addListener(_onRemoteChanged);
  }

  ValueListenable<bool>? _remoteVideoWatch;

  void _onRemoteChanged() {
    /* the panel on the call screen is what a failed call is read from: the room this side joined,
       the uid it joined as, and whether the other side's picture is arriving. */
    final e = _session?.engine;
    if (e != null) noteCallDiagnostic('media: ${e.diagnostics}');
    if (mounted) setState(() {});
  }

  /// The site's own reason for refusing a call, in the app's words when it names a state it
  /// knows. Its message wins when it sends one.
  String _refusalText(CallRefused e) {
    if (e.message.isNotEmpty) return e.message;
    switch (e.code) {
      case 'user_not_found':
        return tr('This user cannot be called');
      case 'caller_busy':
      case 'busy':
        return tr('They are on another call');
      case 'insufficient_balance':
        return tr('Recharge to call this user');
      case 'call_id_missing':
        return tr('This call is no longer ringing');
    }
    return '';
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
      _serverVideo = t.isVideo;
      await _join();
      _watchForAnswer();
    } on CallRefused catch (e) {
      /* the site's own words: caller_busy and the balance refusal both arrive this way */
      final said = _refusalText(e);
      if (mounted) setState(() => _error = said.isEmpty ? tr('Could not start the call') : said);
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
    if (t.uid.isEmpty) {
      /* the uid the token was minted for is the only one Agora accepts; joining as this phone's
         own id is the silent refusal this whole fix is about */
      noteCallDiagnostic('join refused: ticket has no uid');
      if (mounted) {
        setState(() {
          _error = tr('Could not connect the call');
          _stage = CallStage.ended;
        });
      }
      return;
    }
    if (!t.isUsable) {
      /* the site has not sent the app id yet: say so instead of showing a call that cannot connect */
      setState(() => _error = tr('Calls are not ready on the site yet'));
      return;
    }
    final s = CallSession(
        ticket: t,
        selfUid: widget.selfUid,
        peerUid: _peerUserId,
        incoming: widget.incoming,
      );
    _session = s;
    try {
      await s.join();
      /* the engine exists from here on: listen for the peer, and redraw once in case they were
         already in the room before the listener went on */
      _watchRemote(s.engine);
      _watchConnection(s.engine);
      final joinedEngine = s.engine;
      if (joinedEngine != null) noteCallDiagnostic('media: ${joinedEngine.diagnostics}');
      if (mounted) setState(() => _stage = CallStage.outgoing);
    } on CallSetupRefused {
      /* the call could not be given a relay: it is refused here, with the reason on the details
         panel, instead of starting on STUN alone and showing "connected" over silence */
      _watchRemote(null);
      await s.hangUp(notifySite: false);
      if (mounted) setState(() => _error = tr('Could not prepare the connection'));
    } catch (e) {
      /* the engine may have half-joined before it failed: stop it rather than leave it running
         behind an error screen. The reason — an Agora error code, a refused token — goes on the
         panel as it is: "could not connect" alone is what left a silent call undiagnosed. */
      noteCallDiagnostic('join failed: $e');
      _watchRemote(null);
      await s.hangUp(notifySite: false);
      if (mounted) setState(() => _error = tr('Could not connect the call'));
    }
  }

  /// A call arrived on this phone: the first line of its story.
  void _noteReceived(CallTicket t) =>
      callDiag(CallDiagEvent.received, callId: t.callId, uid: widget.selfUid);

  void _watchForAnswer() {
    final t = _ticket;
    if (t == null) return;
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(seconds: 2), (timer) async {
      if (!mounted) return timer.cancel();
      try {
        final s = await callStatus(t.callId, uidFallback: widget.selfUid);
        if (!mounted) return timer.cancel();
        /* the site's own row goes into the panel as it changes: when it says answered and the
           engine never received an answer, that contradiction is the whole diagnosis */
        callDiagUpdate(
            siteState:
                '${s.state.isEmpty ? '?' : s.state} @ ${DateTime.now().toIso8601String().substring(11, 19)}');
        if (s.isAnswered) {
          timer.cancel();
          /* the site answered the row: that is not the media. The stage only turns "connected"
             when the peer connection says so, and a call that never gets there says that out loud
             instead of counting a timer over silence. */
          unawaited(_awaitMedia());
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

  /// Wait for the media itself after the site says the call was answered.
  ///
  /// `connectionState` (or, on a peer that only reports ICE, the ICE state) reaching `connected`
  /// is the only proof that packets flow. A `failed` state, or a quarter of a minute with neither,
  /// turns into the failure line rather than a timer over a silent call.
  Future<void> _awaitMedia() async {
    /* only the socket engine reports a peer connection; on any other engine (and in a test with a
       fake one) the answered row is all there is to go on, exactly as before */
    if (_session?.engine is! SocketCallEngine) {
      if (mounted) setState(() => _stage = CallStage.connected);
      return;
    }
    final deadline = DateTime.now().add(const Duration(seconds: 25));
    while (mounted && DateTime.now().isBefore(deadline)) {
      final diag = callDiagnostic.value;
      final conn = diag.connectionState;
      final ice = diag.iceState;
      if (conn == 'connected' || ice == 'connected') {
        if (mounted) {
          setState(() {
            _statusOverride = null;
            _stage = CallStage.connected;
          });
        }
        return;
      }
      if (conn == 'failed' || ice == 'failed') {
        if (mounted) setState(() => _statusOverride = tr('Media failed'));
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }
    if (mounted && _stage != CallStage.connected) {
      setState(() => _statusOverride = tr('Media failed'));
    }
  }

  /// The SDK's own connection state, on the screen.
  ///
  /// A call that joins and stays `connecting`, or one that drops after it connected, is not a call:
  /// the line says so instead of a timer counting over silence. Five seconds is long enough for a
  /// room that is going to connect, and short enough that nobody waits on a call that never will.
  void _watchConnection(CallEngine? engine) {
    if (engine == null) return;
    engine.connection.addListener(() {
      if (!mounted) return;
      final v = engine.connection.value;
      if (v.contains('Disconnected') || v.contains('Failed')) {
        noteCallDiagnostic('connection: $v');
        setState(() => _statusOverride = tr('The connection dropped'));
      }
    });
    _connTimer?.cancel();
    _connTimer = Timer(const Duration(seconds: 6), () {
      if (!mounted) return;
      final v = engine.connection.value;
      if (v.contains('Connected')) return;
      noteCallDiagnostic('still $v after 6s');
      setState(() => _statusOverride = tr('Still connecting'));
    });
  }

  /// The callee picked up: the site answers with this side's own room and token, and only then
  /// does the engine join.
  Future<void> _accept() async {
    final t = _ticket;
    if (t == null) return;
    try {
      /* the caller stops ringing because the site says answered, so the answer goes out first and
         the local ring is torn down alongside it: waiting for the audio to stop before answering
         left the caller ringing */
      unawaited(stopCallRing());
      /* ask for the microphone and camera BEFORE telling the site this call was answered: an
         answer is a promise that this side can hear and speak, and a call that answers into silence
         is worse than a call that never picked up. A refused camera falls back to voice inside the
         engine; a refused microphone stops here, with the caller still ringing. */
      final engine = _session?.engine;
      if (engine != null) {
        try {
          await engine.prepareMedia(video: t.isVideo);
        } catch (e) {
          if (mounted) {
            setState(() {
              _error = tr('Could not use the microphone or camera. Allow them in Settings and try again.');
              _mediaError = true;
              _stage = CallStage.ended;
            });
          }
          return;
        }
      }
      /* the id goes on the in-app log: the site wrote `call_id=0` for an answer that never had
         one, so the next real call says on the phone what it sent */
      callDiag(CallDiagEvent.answered, callId: t.callId, uid: widget.selfUid);
      final id = await resolveCallId(t.callId, uidFallback: widget.selfUid);
      noteCallDiagnostic('answer: call_id=$id');
      final answered = await answerCall(id, uidFallback: widget.selfUid);
      noteCallDiagnostic('answer: ${answered == null ? 'no ticket' : 'ok'}');
      /* The answer is the only ticket this side may join with. Falling back to the caller's ticket
         joined this phone to the caller's room with the caller's token: Agora refuses it without an
         exception, the call looks connected with nobody in it, and the site sees peer=0. A refusal
         the person can see is worth more than a call that pretends. */
      if (answered == null || !answered.hasJoinFields) {
        noteCallDiagnostic('answer-fail: ${answered == null ? 'no-ticket' : 'incomplete-ticket'}');
        await _session?.hangUp(notifySite: true);
        if (mounted) {
          setState(() {
            _error = tr('Could not connect the call');
            _stage = CallStage.ended;
          });
        }
        return;
      }
      noteCallDiagnostic('token from=answer room=${answered.room.length > 8 ? answered.room.substring(0, 8) : answered.room} uid=${answered.uid}');
      if (!mounted) return;
      var ticket = answered;
      /* the ringing ticket is the one that knows whether this is a video call; the answer can come
         back without that flag, and joining audio-only on a video call is a black screen on both
         phones. The call's own flag wins. The answer also leaves out who is on the other end, so
         the ring's own ticket fills that in: without it the call's gift sheet has nobody to send
         to, and a socket call has no peer to reach. */
      if (t.isVideo && !ticket.isVideo) ticket = ticket.copyWith(isVideo: true);
      if (ticket.callerId.isEmpty) {
        ticket = ticket.copyWith(
          callerId: t.callerId,
          callerName: t.callerName,
          callerPicture: t.callerPicture,
          toUserId: t.toUserId,
        );
      }
      _ticket = ticket;
      _video = ticket.isVideo;
      _serverVideo = ticket.isVideo;
      await _join();
      if (mounted) setState(() => _stage = CallStage.connected);
    } on CallRefused catch (e) {
      noteCallDiagnostic('answer: refused ${e.code}');
      final said = _refusalText(e);
      if (mounted) setState(() => _error = said.isEmpty ? tr('Could not answer the call') : said);
    } catch (_) {
      noteCallDiagnostic('answer: failed');
      if (mounted) setState(() => _error = tr('Could not answer the call'));
    }
  }

  Future<void> _decline() async {
    if (_closing) return;
    _closing = true;
    /* the caller stops ringing because of the server's row, not because of this screen's audio, so
       the decline goes out first and the ring is torn down alongside it instead of in front of it */
    final t = _ticket;
    final told = t == null
        ? Future<void>.value()
        : declineCall(t.callId).then((_) {}).catchError((_) {
            /* declining locally still has to close the screen */
          });
    unawaited(stopCallRing());
    await told;
    /* mark the call closed and let that land in a frame before popping: the pop must not
       read as abandoning a live call */
    if (mounted) setState(() => _stage = CallStage.ended);
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) Navigator.of(context).maybePop();
  }

  /// The other side of this call, as the app's own gift sheet needs it: a user id and a name.
  String get _peerUserId {
    final t = _ticket;
    if (widget.incoming) return t?.callerId ?? '';
    final direct = widget.peerUserId ?? '';
    if (direct.isNotEmpty) return direct;
    return t?.toUserId ?? '';
  }

  /// The gifts that play over the call surface, the same overlay the live room uses.
  final GiftOverlayController _gifts = GiftOverlayController();

  /// A gift this person just sent, drawn on the call surface.
  ///
  /// The sheet sent it and nothing showed it, which is what he photographed: a gift that leaves the
  /// wallet and never appears. The event is built from the sheet's own row so the art, the sound and
  /// the size are the site's, not the app's invention.
  void _showGift(Map gift) {
    final event = giftEventForCall(gift, 'me');
    _gifts.push(event);
    playGiftSound(enabled: giftSoundEnabled(context), url: resolveGiftSound(event.sound));
  }

  /// Gifts are the app's own: the same sheet, catalog and wallet PIN as a profile, sent to the
  /// person on the other end of this call.
  void _openGifts() {
    final id = _peerUserId;
    if (id.isEmpty) return;
    final callId = _ticket?.callId ?? '';
    if (callGiftEntryFor(dedicated: _callGiftRoute, callId: callId) ==
        CallGiftEntry.dedicated) {
      showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        builder: (_) => CallGiftSheet(
          callId: callId,
          peerName: widget.peerName,
          onSent: _showGift,
        ),
      );
      return;
    }
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (_) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: SendGiftSheet(
          to: {
            'user_id': id,
            'user_fullname': widget.peerName,
            'user_picture': widget.peerAvatar,
          },
          onSent: _showGift,
        ),
      ),
    );
  }

  Future<void> _hangUp() async {
    if (_closing) return;
    _closing = true;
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
                /* the message asks him to allow the microphone in Settings, so give him the door
                   instead of making him hunt through the phone's settings app */
                if (_mediaError) ...[
                  FilledButton(
                    key: const Key('call_error_settings'),
                    onPressed: () {
                      openAppSettings();
                    },
                    child: Text(tr('Open settings')),
                  ),
                  const SizedBox(height: 8),
                ],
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
        /* backing out of a ring means refusing it: the caller has to stop ringing now, not at the
           site's own timeout */
        if (_stage == CallStage.incoming && _session == null) {
          _decline();
          return;
        }
        _hangUp();
      },
      child: Stack(children: [
        CallScreen(
      peerName: widget.peerName,
      peerAvatar: widget.peerAvatar,
      peerVerified: widget.peerVerified,
      kind: _serverVideo ? CallKind.video : CallKind.audio,
      stage: _stage,
      statusOverride: _statusOverride,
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
      onGift: _peerUserId.isEmpty ? null : _openGifts,
      onLook: (look) async => await engine?.setLook(look),
      initialSpeaker: _session?.speaker ?? _video,
      initialCameraOn: _video,
      remoteBuilder: engine == null ? null : () => engine.remoteView() ?? const SizedBox.shrink(),
      remoteVideoLive: engine?.remoteVideoLive.value ?? false,
      /* always on, not behind a flag: any screenshot then carries the whole story */
      diagnostics: engine?.diagnostics,
      localBuilder: engine == null ? null : () => engine.localView() ?? const SizedBox.shrink(),
        ),
        /* the gift plays over the picture and never takes a tap: the controls underneath stay
           reachable while it is on screen */
        Positioned.fill(
          child: IgnorePointer(
            child: GiftOverlay(
              key: const ValueKey('call_gift_overlay'),
              controller: _gifts,
            ),
          ),
        ),
      ]),
    );
    if (!frameProbeBuild) return screen;
    return Stack(children: [
      screen,
      const Positioned(left: 8, bottom: 8, child: FrameProbeBadge()),
    ]);
  }
}

/// The gift event the call surface draws for a gift the sheet just sent.
///
/// Built from the sheet's own row, so the art, the sound and the name are the site's catalogue and
/// not something the app invented. The id is the call's own, because the call has no gift poll to
/// dedupe against yet.
LiveGiftEvent giftEventForCall(Map gift, String from) {
  String s(dynamic v) => (v ?? '').toString();
  return LiveGiftEvent(
    id: 'call-${DateTime.now().microsecondsSinceEpoch}',
    giftId: s(gift['id']),
    from: from,
    name: s(gift['name'] ?? gift['title']),
    image: s(gift['image'] ?? gift['image_url']),
    media: s(gift['media']),
    mediaType: s(gift['media_type']),
    sound: s(gift['sound'] ?? gift['sound_url']),
  );
}

/// Who the call is with, resolved from everything the chat already knows.
///
/// The chat's payload carries the other person's name as `name`, while a screen opened from a list
/// carries it as `user_fullname` on the user map, and the call screen was being handed neither:
/// it drew a grey circle and no name, which is what he photographed. The id is the same id the
/// money control uses, so a call and a transfer can never name two different people.
({String id, String name, String avatar}) callPeer({
  required Map conversation,
  Map? user,
  String? fallbackId,
}) {
  String first(List<dynamic> values) {
    for (final v in values) {
      final s = (v ?? '').toString().trim();
      if (s.isNotEmpty) return s;
    }
    return '';
  }

  return (
    id: first([user?['user_id'], conversation['user_id'], fallbackId]),
    name: first([
      user?['user_fullname'],
      conversation['user_fullname'],
      conversation['name'],
      user?['user_name'],
      conversation['user_name'],
    ]),
    avatar: first([user?['user_picture'], conversation['user_picture']]),
  );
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
  bool peerVerified = false,
}) async {
  try {
    final t = await createCall(userId: peerUserId, video: video, uidFallback: selfUid);
    if (!context.mounted) return;
    if (t == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Could not start the call'))));
      return;
    }
    await Navigator.of(context).push(MediaPageRoute(builder: (_) => CallFlowScreen(
        peerName: peerName,
        peerAvatar: peerAvatar,
        peerVerified: peerVerified,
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
