import 'call_socket_engine.dart' show noteCallDiagnostic;
import 'dart:async';

import 'package:agora_rtc_engine/agora_rtc_engine.dart';

import 'frame_probe.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'call_api.dart';
import 'call_diag.dart';

/// What the call screen needs from a real-time engine, and nothing else.
///
/// The screen was built against this shape before any engine existed, and the Agora implementation
/// below is the only place the SDK is named. Tests use [FakeCallEngine], so the screen's states can
/// be checked without a device, a network or a token.
abstract class CallEngine {
  /// Ask for the microphone and camera before the site is told the call was answered.
  ///
  /// Answering is a promise that this side can hear and speak. An engine that cannot acquire the
  /// media throws here, and the screen then leaves the caller ringing instead of answering into
  /// silence. Agora acquires its own media on join, so it has nothing to do.
  Future<void> prepareMedia({required bool video}) async {}

  Future<void> join({
    required String appId,
    required String channel,
    required String token,
    required String uid,
    required bool video,
    /* the socket engine needs these; Agora ignores them, and the screens pass them always */
    String peerUid = '',
    String callId = '',
    bool incoming = false,
  });
  Future<void> leave();
  Future<void> setMuted(bool muted);
  Future<void> setSpeaker(bool on);
  Future<void> setCameraEnabled(bool on);
  Future<void> switchCamera();

  /// The camera's look, by the same names the live studio uses. A call and a broadcast are the same
  /// camera on the same SDK, so a member who picks a look in one expects it in the other.
  Future<void> setLook(String look) async {}

  /// The remote video, once someone is in the channel. Null before that.
  Widget? remoteView({Key? key});

  /// The local camera preview. Null for an audio call.
  Widget? localView({Key? key});

  /// The other side arrived, or left.
  ValueListenable<bool> get remotePresent;

  /// The other side's picture is actually arriving, not just their presence in the channel.
  ///
  /// A call can be connected with the peer joined and still draw nothing: their camera is off, or
  /// the first frame has not been decoded yet. The screen uses this to put the person's picture and
  /// name in the window instead of leaving a black rectangle that reads as a broken call.
  ValueListenable<bool> get remoteVideoLive;

  /// One short line about this side of the call, for the diagnostics build: the room it joined, the
  /// uid it joined as, and the peer's uid once they arrive. Empty when the engine has nothing to say.
  String get diagnostics;

  Future<void> dispose();
}

/// Builds the engine. A test swaps this for one that returns [FakeCallEngine].
Future<CallEngine> Function() createCallEngine = () async => AgoraCallEngine();

/// Agora, and the only file that knows its name.
class AgoraCallEngine implements CallEngine {
  /// [debugVideo] builds the engine as a video call without joining anything, so a widget test can
  /// prove the remote canvas without an SDK or a device.
  AgoraCallEngine({@visibleForTesting bool debugVideo = false}) : _video = debugVideo;

  /// Replaces the Agora view in tests. The uid it is called with is the one the canvas was built
  /// for, which is the whole point of the test below it.
  @visibleForTesting
  static Widget Function(int uid)? debugRemoteBuilder;

  /// What `onUserJoined` does, without the SDK: the one path the real callback takes.
  @visibleForTesting
  void debugPeerJoined(int uid) => _peerJoined(uid);

  /// And what `onUserOffline` does.
  @visibleForTesting
  void debugPeerLeft(int uid) => _peerLeft(uid);

  /// Agora asks for its own camera and microphone when it joins, so this has nothing to acquire;
  /// it exists so the screen can treat every engine the same way.
  @override
  Future<void> prepareMedia({required bool video}) async {}

  RtcEngine? _engine;
  int _remoteUid = 0;
  /* the uid this side actually joined as: when the site's uid is not a number we join as 0 and the
     SDK picks one, and the remote view has to be told the uid the SDK chose, not the one we asked for */
  int _localUid = 0;
  String _appId = '';
  final ValueNotifier<bool> _remote = ValueNotifier<bool>(false);
  final ValueNotifier<bool> _remoteVideo = ValueNotifier<bool>(false);
  /* the uid the remote canvas was built with, as a value the view itself listens to: the peer
     joins after the screen has already been built, and a canvas built for uid 0 never shows the
     picture even though the call is connected. The view rebuilds from this, not from a screen
     rebuild that may never come. */
  final ValueNotifier<int> _remoteUidValue = ValueNotifier<int>(0);
  bool _video = false;
  String _channel = '';
  /// Whether the token's own channel equals the room this side entered.
  bool _tokenChannelMatches = true;
  /// The return codes the SDK gave, and the channel it says it joined. A profile that was never
  /// applied is invisible otherwise: both phones sit in the same room name and see nobody.
  int _profileCode = -1;
  int _joinCode = -1;
  String _joinedChannel = '';
  String _conn = 'idle';

  @override
  ValueListenable<bool> get remotePresent => _remote;

  @override
  ValueListenable<bool> get remoteVideoLive => _remoteVideo;

  @override
  String get diagnostics {
    /* the app id is on the line because a call that joins with one project and a token minted for
       another fails exactly like a call nobody answers */
    final app = _appId.length > 8 ? _appId.substring(0, 8) : _appId;
    /* the whole room, not the first eight characters: a channel that differs in one character looks
       identical in a shortened line, and that difference is the one being chased */
    return 'app=$app room=$_channel len=${_channel.length} uid=$_localUid '
        'join_uid=$_localUid profile=communication '
        'token_channel_matches=${_tokenChannelMatches ? 'yes' : 'no'} '
        'profile_rc=$_profileCode join_rc=$_joinCode sdk_channel=$_joinedChannel conn=$_conn '
        'peer=$_remoteUid canvas uid=${_remoteUidValue.value} video=${_remoteVideo.value}';
  }

  @override
  Future<void> join({
    required String appId,
    required String channel,
    required String token,
    required String uid,
    required bool video,
    String peerUid = '',
    String callId = '',
    bool incoming = false,
  }) async {
    if (appId.isEmpty || channel.isEmpty) {
      throw StateError('call without an app id or a channel');
    }
    _video = video;
    _channel = channel;
    _callId = callId;
    _appId = appId;
    final engine = createAgoraRtcEngine();
    _engine = engine;
    await engine.initialize(RtcEngineContext(appId: appId));
    /* A join that the server refuses arrives here, not as an exception from joinChannel, so the
       result has to be waited for: otherwise a call that never carried a byte looks connected. */
    final joined = Completer<void>();
    ErrorCodeType? firstError;
    engine.registerEventHandler(RtcEngineEventHandler(
      onConnectionStateChanged: (RtcConnection connection, ConnectionStateType state,
          ConnectionChangedReasonType reason) {
        _conn = '$state';
        noteCallDiagnostic('conn=$_conn reason=$reason');
      },
      onJoinChannelSuccess: (RtcConnection connection, int elapsed) {
        _localUid = connection.localUid ?? _localUid;
        /* the channel the SDK says it joined, not the one the ticket named */
        _joinedChannel = connection.channelId ?? '';
        debugPrint('call: joined room=$channel uid=$_localUid in ${elapsed}ms');
        noteCallDiagnostic('joined uid=$_localUid in ${elapsed}ms');
        callDiag(CallDiagEvent.joinOk,
            callId: callId,
            room: _joinedChannel.isEmpty ? channel : _joinedChannel,
            uid: '$_localUid',
            code: 'profile:$_profileCode',
            reason: 'sdk channel:$_joinedChannel app:${appId.length > 8 ? appId.substring(0, 8) : appId} conn:$_conn');
        if (!joined.isCompleted) joined.complete();
      },
      onError: (ErrorCodeType err, String msg) {
        debugPrint('call: agora error $err ($msg) room=$channel');
        noteCallDiagnostic('agora error $err ($msg)');
        callDiag(CallDiagEvent.joinFail,
            callId: callId, code: '$err', reason: '$msg', room: channel, uid: uid);
        if (!joined.isCompleted) {
          firstError = err;
          joined.complete();
        }
      },
      onUserJoined: (RtcConnection connection, int uid, int elapsed) {
        debugPrint('call: remote uid=$uid joined room=$channel');
        _peerJoined(uid);
      },
      /* The line that says whether the other side's picture is coming: a joined peer with a muted
         camera stays at stopped, and the screen then draws the person instead of a black window. */
      onRemoteVideoStateChanged: (RtcConnection connection, int remoteUid,
          RemoteVideoState state, RemoteVideoStateReason reason, int elapsed) {
        final live = state == RemoteVideoState.remoteVideoStateDecoding;
        debugPrint('call: remote video uid=$remoteUid state=$state reason=$reason live=$live');
        if (remoteUid == _remoteUid || _remoteUid == 0) _remoteVideo.value = live;
      },
      onFirstRemoteVideoFrame: (RtcConnection connection, int remoteUid, int width, int height, int elapsed) {
        debugPrint('call: first remote frame uid=$remoteUid ${width}x$height after ${elapsed}ms');
        _remoteVideo.value = true;
      },
      onUserOffline: (RtcConnection connection, int uid, UserOfflineReasonType reason) {
        _peerLeft(uid);
      },
    ));
    noteCallDiagnostic('handlers on: onUserJoined registered room=$channel');
    /* The site's browser joins with mode 'rtc', which is the communication profile, and it sets no
       profile or role of its own. A call that joined the live-broadcasting profile sat in the same
       channel name as the browser and saw nobody: same room, two profiles, no error. */
    /* the SDK returns void here, so a refused profile can only show as a thrown error: 0 means the
       call went through, -1 means it did not */
    try {
      await engine.setChannelProfile(ChannelProfileType.channelProfileCommunication);
      _profileCode = 0;
    } catch (e) {
      _profileCode = -1;
      noteCallDiagnostic('setChannelProfile failed: $e');
    }
    noteCallDiagnostic('setChannelProfile(communication) rc=$_profileCode');
    callDiag(CallDiagEvent.token,
        callId: callId,
        room: channel,
        uid: uid,
        reason: 'setChannelProfile rc:$_profileCode');
    /* the channel inside the token must be the channel about to be entered */
    final inToken = tokenChannel(token);
    _tokenChannelMatches = inToken.isEmpty || inToken == channel;
    if (!_tokenChannelMatches) {
      noteCallDiagnostic('token channel mismatch token=$inToken room=$channel');
      callDiag(CallDiagEvent.joinFail,
          callId: callId,
          code: 'token_channel',
          reason: 'token channel is $inToken room is $channel');
      throw StateError('the token was minted for another channel');
    }
    await engine.setClientRole(role: ClientRoleType.clientRoleBroadcaster);
    if (video) {
      await engine.enableVideo();
      /* the picture a person sends must be the right way round for the person receiving it. The
         selfie preview is mirrored so it feels like a mirror; the published stream never is. Both
         are stated rather than left to the SDK's default, which is what put a flipped picture on
         the far end. */
      await engine.setLocalVideoMirrorMode(VideoMirrorModeType.videoMirrorModeDisabled);
      await engine.startPreview();
    }
    /* One line per device: the room, the uid this side joined as, and a short token prefix. A call
       that joins but never carries media is otherwise indistinguishable from a working one. */
    final shortToken = token.length <= 12 ? token : token.substring(0, 12);
    _localUid = int.tryParse(uid) ?? 0;
    debugPrint('call: joining room=$channel uid=$_localUid video=$video token=$shortToken...');
    /* the request itself is a panel line: an answer that never comes then reads as "sent, never
       joined" instead of nothing at all */
    callDiag(CallDiagEvent.token,
        callId: callId,
        role: tokenRole(token),
        room: channel,
        uid: uid,
        tokenLen: token.length,
        reason: 'from:answer');
    noteCallDiagnostic('join sent app=${appId.length > 8 ? appId.substring(0, 8) : appId} room=${channel.length > 8 ? channel.substring(0, 8) : channel} uid=$_localUid');
    try {
      await engine.joinChannel(
        token: token,
        channelId: channel,
        uid: int.tryParse(uid) ?? 0,
        options: ChannelMediaOptions(
          channelProfile: ChannelProfileType.channelProfileCommunication,
          clientRoleType: ClientRoleType.clientRoleBroadcaster,
          publishCameraTrack: video,
          publishMicrophoneTrack: true,
          autoSubscribeAudio: true,
          autoSubscribeVideo: video,
        ),
      );
      _joinCode = 0;
      noteCallDiagnostic('joinChannel returned without error');
      await joined.future.timeout(const Duration(seconds: 12));
    } on TimeoutException {
      /* the site answered, the SDK did not: the panel says which of the two stopped */
      noteCallDiagnostic('join timeout after 12s');
      callDiag(CallDiagEvent.joinFail,
          callId: callId, code: 'timeout', reason: 'no join within 12s', room: channel, uid: uid);
      throw StateError('the call did not join within 12 seconds');
    }
    if (firstError != null) {
      throw StateError('agora refused the join: $firstError');
    }
    /* Probe builds only: put the native frame hook on this engine and say whether it took. */
    if (frameProbeBuild && video) {
      final handle = engine.getApiEngineHandle();
      final installed = await installFrameProbe(handle);
      debugPrint('call: frame probe handle=$handle install=$installed');
    }
  }

  @override
  Future<void> leave() async {
    callDiag(CallDiagEvent.leave, callId: _callId, room: _channel, uid: '$_localUid');
    try {
      await _engine?.leaveChannel();
    } catch (_) {
      /* leaving a channel we never joined is not an error worth showing */
    }
    _remoteUid = 0;
    _remoteUidValue.value = 0;
    _remote.value = false;
    _remoteVideo.value = false;
  }

  /// The camera's own look, built from the beauty options this SDK ships, exactly as the live
  /// studio does it: four settings, and the same names on both screens.
  @override
  Future<void> setLook(String look) async {
    final engine = _engine;
    if (engine == null) return;
    final off = look.isEmpty || look == 'none';
    final options = switch (look) {
      'soft' => const BeautyOptions(
          lighteningContrastLevel: LighteningContrastLevel.lighteningContrastNormal,
          lighteningLevel: 0.2,
          smoothnessLevel: 0.35,
          rednessLevel: 0.1,
          sharpnessLevel: 0.1),
      'strong' => const BeautyOptions(
          lighteningContrastLevel: LighteningContrastLevel.lighteningContrastHigh,
          lighteningLevel: 0.35,
          smoothnessLevel: 0.65,
          rednessLevel: 0.15,
          sharpnessLevel: 0.1),
      'bright' => const BeautyOptions(
          lighteningContrastLevel: LighteningContrastLevel.lighteningContrastNormal,
          lighteningLevel: 0.65,
          smoothnessLevel: 0.2,
          rednessLevel: 0.05,
          sharpnessLevel: 0.2),
      _ => const BeautyOptions(),
    };
    try {
      await engine.setBeautyEffectOptions(enabled: !off, options: options);
    } catch (_) {
      /* a phone that cannot do it keeps the camera as it is rather than dropping the picture */
    }
  }

  @override
  Future<void> setMuted(bool muted) async => _engine?.muteLocalAudioStream(muted);

  @override
  Future<void> setSpeaker(bool on) async => _engine?.setEnableSpeakerphone(on);

  @override
  Future<void> setCameraEnabled(bool on) async => _engine?.muteLocalVideoStream(!on);

  @override
  Future<void> switchCamera() async => _engine?.switchCamera();

  /// One place the peer's arrival lands: the panel line, the uid the canvas is built for, and the
  /// flag the screen draws the picture on. The SDK callback and a test both come through here.
  /// The call this engine is serving, so a line written outside `join` still names it.
  String _callId = '';

  void _peerJoined(int uid) {
    /* the line that separates "nobody is in my room" from "they are here and the media is not":
       the panel shows it, so a screenshot answers it without a log reader */
    noteCallDiagnostic('onUserJoined uid=$uid');
    callDiag(CallDiagEvent.peers, callId: _callId, room: _channel, uid: '$uid', peers: 1);
    _remoteUid = uid;
    _remoteUidValue.value = uid;
    _remote.value = true;
  }

  void _peerLeft(int uid) {
    if (uid != _remoteUid) return;
    _remoteUid = 0;
    _remoteUidValue.value = 0;
    _remote.value = false;
    _remoteVideo.value = false;
  }

  /// The other person's picture: never mirrored.
  VideoCanvas remoteCanvas(int uid) =>
      VideoCanvas(uid: uid, mirrorMode: VideoMirrorModeType.videoMirrorModeDisabled);

  /// The person's own preview: not mirrored. The owner asked for the ordinary picture in a call as
  /// well as in a live, so nothing on this phone flips it and nothing on the other side does either.
  VideoCanvas localCanvas() =>
      const VideoCanvas(uid: 0, mirrorMode: VideoMirrorModeType.videoMirrorModeDisabled);

  @override
  Widget? remoteView({Key? key}) {
    if (!_video) return null;
    /* listens to the uid, so the picture appears when the peer joins even if nothing else on the
       screen rebuilds. The key carries the uid: a reused element would keep the canvas it was
       first set up with, and that is the black window this fixes. */
    return ValueListenableBuilder<int>(
      key: key,
      valueListenable: _remoteUidValue,
      builder: (context, uid, _) {
        if (uid == 0) return const SizedBox.shrink();
        final probe = debugRemoteBuilder;
        if (probe != null) return probe(uid);
        if (_engine == null) return const SizedBox.shrink();
        return AgoraVideoView(
          key: ValueKey('remote_canvas_$uid'),
          controller: VideoViewController.remote(
            rtcEngine: _engine!,
            canvas: remoteCanvas(uid),
            connection: RtcConnection(channelId: _channel, localUid: _localUid),
            useAndroidSurfaceView: true,
          ),
        );
      },
    );
  }

  @override
  Widget? localView({Key? key}) {
    if (!_video || _engine == null) return null;
    return AgoraVideoView(
      key: key,
      controller: VideoViewController(
        rtcEngine: _engine!,
        canvas: localCanvas(),
      ),
    );
  }

  @override
  Future<void> dispose() async {
    _remote.dispose();
    _remoteUidValue.dispose();
    final e = _engine;
    _engine = null;
    try {
      await e?.leaveChannel();
      await e?.release();
    } catch (_) {
      /* a released engine throwing on the way out changes nothing */
    }
  }
}

/// One call, end to end: the ticket from the site, the engine, and the heartbeat that keeps the
/// row alive while it runs. The screen drives this and never touches either piece directly.
class CallSession {
  final CallTicket ticket;
  final String selfUid;

  /// The other person's user id: the socket engine calls this uid directly.
  final String peerUid;

  /// Whether this side is answering rather than calling.
  final bool incoming;
  CallEngine? _engine;
  Timer? _beat;
  bool _muted = false;
  /* a video call comes up on the speaker, a voice call on the earpiece: the route the screen shows
     is the route the engine gets, and both start from the same value */
  bool _speaker;
  bool _cameraOn = true;
  bool _ended = false;

  CallSession({
    required this.ticket,
    required this.selfUid,
    this.peerUid = '',
    this.incoming = false,
  }) : _speaker = ticket.isVideo;

  CallEngine? get engine => _engine;
  bool get muted => _muted;
  bool get speaker => _speaker;
  bool get cameraOn => _cameraOn;

  /// Joins the room. Throws [StateError] when the site did not give enough to join, so the caller
  /// can show "the site has not finished setting calls up" instead of a black screen.
  Future<void> join() async {
    if (!ticket.isUsable) throw StateError('call ticket is not usable');
    /* what the site handed this side, on one line, next to the line the engine writes: two phones
       whose panels disagree on the room or the uid are in two rooms, and the screenshots say so */
    final app = ticket.appId.length > 8 ? ticket.appId.substring(0, 8) : ticket.appId;
    final room = ticket.room.length > 8 ? ticket.room.substring(0, 8) : ticket.room;
    noteCallDiagnostic('transport=agora ticket app=$app room=$room uid=$selfUid'
        '${ticket.uid.isNotEmpty && ticket.uid != selfUid ? ' (site uid=${ticket.uid})' : ''}'
        ' token=${ticket.token.isEmpty ? 'none' : 'ok'} video=${ticket.isVideo}');
    final e = await createCallEngine();
    _engine = e;
    /* the uid the token was minted for, not the one this screen happens to hold: Agora refuses a
       join whose uid does not match the token (109/110), and the call then looks connected with
       nobody in it. The site's uid wins; the screen's own is only the fallback. */
    final joinUid = ticket.uid.isNotEmpty ? ticket.uid : selfUid;
    await e.join(
      appId: ticket.appId,
      channel: ticket.room,
      token: ticket.token,
      uid: joinUid,
      video: ticket.isVideo,
      peerUid: peerUid,
      callId: ticket.callId,
      incoming: incoming,
    );
    /* set the audio route at join rather than only when he taps the button, so a video call is not
       silently on the earpiece while the screen says the speaker is on */
    await e.setSpeaker(_speaker);
    /* the site ends abandoned rows itself; this keeps a live call from looking abandoned */
    _beat = Timer.periodic(const Duration(seconds: 20), (_) => _heartbeat());
  }

  Future<void> _heartbeat() async {
    if (_ended) return;
    try {
      await callHeartbeat(ticket.callId);
    } catch (_) {
      /* a missed beat is not a reason to drop a call that is still working */
    }
  }

  Future<void> setMuted(bool v) async {
    _muted = v;
    await _engine?.setMuted(v);
  }

  Future<void> setSpeaker(bool v) async {
    _speaker = v;
    await _engine?.setSpeaker(v);
  }

  Future<void> setCameraOn(bool v) async {
    _cameraOn = v;
    await _engine?.setCameraEnabled(v);
  }

  Future<void> flipCamera() async => _engine?.switchCamera();

  /// Hangs up: tells the site, then stops the engine. The order matters, because the site's row is
  /// what the other side polls to learn the call is over.
  Future<void> hangUp({bool notifySite = true}) async {
    if (_ended) return;
    _ended = true;
    _beat?.cancel();
    _beat = null;
    if (notifySite) {
      try {
        await endCall(ticket.callId);
      } catch (_) {
        /* the engine still has to stop even when the site call fails */
      }
    }
    await _engine?.leave();
    await _engine?.dispose();
    _engine = null;
  }
}

/// A stand-in engine for tests: records what it was asked to do.
class FakeCallEngine implements CallEngine {
  final List<String> calls = [];
  /// Every look this engine was asked for, so a test can prove the chip reached the camera.
  final List<String> looks = [];
  final ValueNotifier<bool> _remote = ValueNotifier<bool>(false);
  final ValueNotifier<bool> _remoteVideo = ValueNotifier<bool>(false);
  bool joined = false;
  String? appId, channel, token, uid;

  /// A test can make the media step fail, the way a refused microphone does.
  Object? mediaError;
  bool mediaAsked = false;
  bool? mediaWantedVideo;

  @override
  Future<void> prepareMedia({required bool video}) async {
    mediaAsked = true;
    mediaWantedVideo = video;
    if (mediaError != null) throw mediaError!;
  }
  bool video = false;

  @override
  ValueListenable<bool> get remotePresent => _remote;

  @override
  ValueListenable<bool> get remoteVideoLive => _remoteVideo;

  @override
  String get diagnostics => 'fake uid=$uid room=$channel';

  void arrive() => _remote.value = true;
  void leaveRemote() {
    _remote.value = false;
    _remoteVideo.value = false;
  }

  /// A test makes the peer's picture start arriving, or stop while they stay in the call.
  void remoteVideo(bool live) => _remoteVideo.value = live;

  @override
  Future<void> join({
    required String appId,
    required String channel,
    required String token,
    required String uid,
    required bool video,
    String peerUid = '',
    String callId = '',
    bool incoming = false,
  }) async {
    this.appId = appId;
    this.channel = channel;
    this.token = token;
    this.uid = uid;
    this.video = video;
    joined = true;
    calls.add('join');
  }

  @override
  Future<void> leave() async {
    joined = false;
    calls.add('leave');
  }

  @override
  Future<void> setLook(String look) async => looks.add(look);

  @override
  Future<void> setMuted(bool muted) async => calls.add('muted:$muted');

  @override
  Future<void> setSpeaker(bool on) async => calls.add('speaker:$on');

  @override
  Future<void> setCameraEnabled(bool on) async => calls.add('camera:$on');

  @override
  Future<void> switchCamera() async => calls.add('flip');

  @override
  Widget? remoteView({Key? key}) => _remote.value ? const SizedBox(key: Key('fake-remote')) : null;

  @override
  Widget? localView({Key? key}) => video ? const SizedBox(key: Key('fake-local')) : null;

  @override
  Future<void> dispose() async => calls.add('dispose');
}
