import 'dart:async';

import 'package:agora_rtc_engine/agora_rtc_engine.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'call_api.dart';

/// What the call screen needs from a real-time engine, and nothing else.
///
/// The screen was built against this shape before any engine existed, and the Agora implementation
/// below is the only place the SDK is named. Tests use [FakeCallEngine], so the screen's states can
/// be checked without a device, a network or a token.
abstract class CallEngine {
  Future<void> join({
    required String appId,
    required String channel,
    required String token,
    required String uid,
    required bool video,
  });
  Future<void> leave();
  Future<void> setMuted(bool muted);
  Future<void> setSpeaker(bool on);
  Future<void> setCameraEnabled(bool on);
  Future<void> switchCamera();

  /// The remote video, once someone is in the channel. Null before that.
  Widget? remoteView({Key? key});

  /// The local camera preview. Null for an audio call.
  Widget? localView({Key? key});

  /// The other side arrived, or left.
  ValueListenable<bool> get remotePresent;

  Future<void> dispose();
}

/// Builds the engine. A test swaps this for one that returns [FakeCallEngine].
Future<CallEngine> Function() createCallEngine = () async => AgoraCallEngine();

/// Agora, and the only file that knows its name.
class AgoraCallEngine implements CallEngine {
  RtcEngine? _engine;
  int _remoteUid = 0;
  final ValueNotifier<bool> _remote = ValueNotifier<bool>(false);
  bool _video = false;
  String _channel = '';
  String _uid = '';

  @override
  ValueListenable<bool> get remotePresent => _remote;

  @override
  Future<void> join({
    required String appId,
    required String channel,
    required String token,
    required String uid,
    required bool video,
  }) async {
    if (appId.isEmpty || channel.isEmpty) {
      throw StateError('call without an app id or a channel');
    }
    _video = video;
    _channel = channel;
    _uid = uid;
    final engine = createAgoraRtcEngine();
    _engine = engine;
    await engine.initialize(RtcEngineContext(appId: appId));
    engine.registerEventHandler(RtcEngineEventHandler(
      onUserJoined: (RtcConnection connection, int uid, int elapsed) {
        _remoteUid = uid;
        _remote.value = true;
      },
      onUserOffline: (RtcConnection connection, int uid, UserOfflineReasonType reason) {
        if (uid == _remoteUid) {
          _remoteUid = 0;
          _remote.value = false;
        }
      },
    ));
    await engine.setChannelProfile(ChannelProfileType.channelProfileCommunication);
    if (video) {
      await engine.enableVideo();
      await engine.startPreview();
    }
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
  }

  @override
  Future<void> leave() async {
    try {
      await _engine?.leaveChannel();
    } catch (_) {
      /* leaving a channel we never joined is not an error worth showing */
    }
    _remoteUid = 0;
    _remote.value = false;
  }

  @override
  Future<void> setMuted(bool muted) async => _engine?.muteLocalAudioStream(muted);

  @override
  Future<void> setSpeaker(bool on) async => _engine?.setEnableSpeakerphone(on);

  @override
  Future<void> setCameraEnabled(bool on) async => _engine?.muteLocalVideoStream(!on);

  @override
  Future<void> switchCamera() async => _engine?.switchCamera();

  @override
  Widget? remoteView({Key? key}) {
    if (!_video || _remoteUid == 0) return null;
    return AgoraVideoView(
      key: key,
      controller: VideoViewController.remote(
        rtcEngine: _engine!,
        canvas: VideoCanvas(uid: _remoteUid),
        connection: RtcConnection(channelId: _channel, localUid: int.tryParse(_uid) ?? 0),
        useAndroidSurfaceView: true,
      ),
    );
  }

  @override
  Widget? localView({Key? key}) {
    if (!_video || _engine == null) return null;
    return AgoraVideoView(
      key: key,
      controller: VideoViewController(
        rtcEngine: _engine!,
        canvas: const VideoCanvas(uid: 0),
      ),
    );
  }

  @override
  Future<void> dispose() async {
    _remote.dispose();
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
  CallEngine? _engine;
  Timer? _beat;
  bool _muted = false;
  bool _speaker = true;
  bool _cameraOn = true;
  bool _ended = false;

  CallSession({required this.ticket, required this.selfUid});

  CallEngine? get engine => _engine;
  bool get muted => _muted;
  bool get speaker => _speaker;
  bool get cameraOn => _cameraOn;

  /// Joins the room. Throws [StateError] when the site did not give enough to join, so the caller
  /// can show "the site has not finished setting calls up" instead of a black screen.
  Future<void> join() async {
    if (!ticket.isUsable) throw StateError('call ticket is not usable');
    final e = await createCallEngine();
    _engine = e;
    await e.join(
      appId: ticket.appId,
      channel: ticket.room,
      token: ticket.token,
      uid: selfUid,
      video: ticket.isVideo,
    );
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
  final ValueNotifier<bool> _remote = ValueNotifier<bool>(false);
  bool joined = false;
  String? appId, channel, token, uid;
  bool video = false;

  @override
  ValueListenable<bool> get remotePresent => _remote;

  void arrive() => _remote.value = true;
  void leaveRemote() => _remote.value = false;

  @override
  Future<void> join({
    required String appId,
    required String channel,
    required String token,
    required String uid,
    required bool video,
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
