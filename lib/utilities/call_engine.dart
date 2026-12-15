import 'dart:async';

import 'package:agora_rtc_engine/agora_rtc_engine.dart';

import 'frame_probe.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'call_api.dart';
import 'call_filter_camera.dart';
import 'call_filters.dart';

const _callFiltersExperiment = bool.fromEnvironment('CALL_FILTERS_EXPERIMENT');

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
  /* the uid this side actually joined as: when the site's uid is not a number we join as 0 and the
     SDK picks one, and the remote view has to be told the uid the SDK chose, not the one we asked for */
  int _localUid = 0;
  final ValueNotifier<bool> _remote = ValueNotifier<bool>(false);
  bool _video = false;
  String _channel = '';
  int? _customTrack;
  CallFilterCamera? _filtered;
  Future<void> _cameraChanges = Future<void>.value();
  bool _leaving = false;

  ValueListenable<bool>? get filteredPreviewReady => _filtered?.ready;
  CallLook? get chosenLook => _filtered?.look;

  void chooseLook(CallLook look) {
    if (kOfferedLookKeys.contains(look.key)) _filtered?.look = look;
  }

  Future<void> _cameraChange(Future<void> Function() operation) {
    final result = _cameraChanges.then((_) => operation());
    _cameraChanges =
        result.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return result;
  }

  Future<void> _stopExternal() => _cameraChange(() async {
        final camera = _filtered;
        final track = _customTrack;
        final engine = _engine;
        _customTrack = null;
        if (camera == null || engine == null) return;
        try {
          await camera.stop();
        } finally {
          try {
            await engine.stopPreview(
                sourceType: VideoSourceType.videoSourceCustom);
          } finally {
            if (track != null) await engine.destroyCustomVideoTrack(track);
          }
        }
      });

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
    final engine = createAgoraRtcEngine();
    _engine = engine;
    await engine.initialize(RtcEngineContext(appId: appId));
    /* A join that the server refuses arrives here, not as an exception from joinChannel, so the
       result has to be waited for: otherwise a call that never carried a byte looks connected. */
    final joined = Completer<void>();
    ErrorCodeType? firstError;
    engine.registerEventHandler(RtcEngineEventHandler(
      onJoinChannelSuccess: (RtcConnection connection, int elapsed) {
        _localUid = connection.localUid ?? _localUid;
        debugPrint('call: joined room=$channel uid=$_localUid in ${elapsed}ms');
        if (!joined.isCompleted) joined.complete();
      },
      onError: (ErrorCodeType err, String msg) {
        debugPrint('call: agora error $err ($msg) room=$channel');
        if (!joined.isCompleted) {
          firstError = err;
          joined.complete();
        }
      },
      onUserJoined: (RtcConnection connection, int uid, int elapsed) {
        if (_leaving) return;
        debugPrint('call: remote uid=$uid joined room=$channel');
        _remoteUid = uid;
        _remote.value = true;
      },
      onUserOffline:
          (RtcConnection connection, int uid, UserOfflineReasonType reason) {
        if (!_leaving && uid == _remoteUid) {
          _remoteUid = 0;
          _remote.value = false;
        }
      },
    ));
    await engine
        .setChannelProfile(ChannelProfileType.channelProfileCommunication);
    if (video) {
      await engine.enableVideo();
      /* the picture a person sends must be the right way round for the person receiving it. The
         selfie preview is mirrored so it feels like a mirror; the published stream never is. Both
         are stated rather than left to the SDK's default, which is what put a flipped picture on
         the far end. */
      await engine
          .setLocalVideoMirrorMode(VideoMirrorModeType.videoMirrorModeDisabled);
      final experimental = _callFiltersExperiment &&
          !kIsWeb &&
          (defaultTargetPlatform == TargetPlatform.android ||
              defaultTargetPlatform == TargetPlatform.iOS);
      if (!experimental) {
        await engine.startPreview();
      } else {
        await _cameraChange(() async {
          if (_leaving) return;
          final track = await engine.createCustomVideoTrack();
          if (track < 0 || track == 0xffffffff) {
            throw StateError('Agora did not create a custom video track');
          }
          _customTrack = track;
          final camera = _filtered = CallFilterCamera(engine, track);
          if (_leaving) return;
          await engine
              .getMediaEngine()
              .setExternalVideoSource(enabled: true, useTexture: false);
          await engine.startPreview(
              sourceType: VideoSourceType.videoSourceCustom);
          if (!_leaving) await camera.start();
        });
      }
    }
    _localUid = int.tryParse(uid) ?? 0;
    debugPrint('call: joining room=$channel uid=$_localUid video=$video');
    if (_leaving) throw StateError('Call ended while opening the camera');
    final track = _customTrack;
    await engine.joinChannel(
      token: token,
      channelId: channel,
      uid: int.tryParse(uid) ?? 0,
      options: ChannelMediaOptions(
        channelProfile: ChannelProfileType.channelProfileCommunication,
        clientRoleType: ClientRoleType.clientRoleBroadcaster,
        publishCameraTrack: video && track == null,
        publishCustomVideoTrack: track == null ? null : true,
        customVideoTrackId: track,
        publishMicrophoneTrack: true,
        autoSubscribeAudio: true,
        autoSubscribeVideo: video,
      ),
    );
    await joined.future.timeout(
      const Duration(seconds: 12),
      onTimeout: () =>
          throw StateError('the call did not join within 12 seconds'),
    );
    if (firstError != null) {
      throw StateError('agora refused the join: $firstError');
    }
    /* Probe builds only: put the native frame hook on this engine and say whether it took. */
    if (frameProbeBuild && video && track == null) {
      final handle = engine.getApiEngineHandle();
      final installed = await installFrameProbe(handle);
      debugPrint('call: frame probe handle=$handle install=$installed');
    }
  }

  @override
  Future<void> leave() async {
    _leaving = true;
    try {
      await _stopExternal();
    } catch (_) {
      debugPrint('call: external video teardown needed engine release');
    }
    try {
      await _engine?.leaveChannel();
    } catch (_) {
      /* leaving a channel we never joined is not an error worth showing */
    }
    _remoteUid = 0;
    _remote.value = false;
  }

  @override
  Future<void> setMuted(bool muted) async =>
      _engine?.muteLocalAudioStream(muted);

  @override
  Future<void> setSpeaker(bool on) async => _engine?.setEnableSpeakerphone(on);

  @override
  Future<void> setCameraEnabled(bool on) async {
    final camera = _filtered;
    final engine = _engine;
    if (camera == null || engine == null) {
      await engine?.muteLocalVideoStream(!on);
      return;
    }
    await _cameraChange(() async {
      final track = _customTrack;
      if (_leaving || track == null) return;
      if (!on) {
        try {
          await engine.updateChannelMediaOptions(
              const ChannelMediaOptions(publishCustomVideoTrack: false));
        } finally {
          await camera.stop();
        }
      } else {
        await camera.start();
        try {
          await engine.updateChannelMediaOptions(ChannelMediaOptions(
              publishCameraTrack: false,
              publishCustomVideoTrack: true,
              customVideoTrackId: track));
        } catch (_) {
          await camera.stop();
          rethrow;
        }
      }
    });
  }

  @override
  Future<void> switchCamera() async {
    final camera = _filtered;
    if (camera == null) {
      await _engine?.switchCamera();
      return;
    }
    await _cameraChange(() async {
      if (!_leaving) await camera.flip();
    });
  }

  /// The other person's picture: never mirrored.
  VideoCanvas remoteCanvas(int uid) => VideoCanvas(
      uid: uid, mirrorMode: VideoMirrorModeType.videoMirrorModeDisabled);

  /// The person's own preview: mirrored, and only here. This is a rendering choice on this device,
  /// so it can never reach the other side.
  VideoCanvas localCanvas() {
    final camera = _filtered;
    return VideoCanvas(
        uid: 0,
        sourceType: camera == null ? null : VideoSourceType.videoSourceCustom,
        mirrorMode: camera?.front == false
            ? VideoMirrorModeType.videoMirrorModeDisabled
            : VideoMirrorModeType.videoMirrorModeEnabled);
  }

  @override
  Widget? remoteView({Key? key}) {
    if (!_video || _remoteUid == 0) return null;
    return AgoraVideoView(
      key: key,
      controller: VideoViewController.remote(
        rtcEngine: _engine!,
        canvas: remoteCanvas(_remoteUid),
        connection: RtcConnection(channelId: _channel, localUid: _localUid),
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
        canvas: localCanvas(),
      ),
    );
  }

  @override
  Future<void> dispose() async {
    _leaving = true;
    if (_customTrack != null) await leave();
    _filtered?.ready.dispose();
    _filtered = null;
    _remote.dispose();
    final e = _engine;
    _engine = null;
    try {
      await e?.leaveChannel();
    } catch (_) {
      // Release the engine even if it had already left.
    } finally {
      await e?.release();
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
  /* a video call comes up on the speaker, a voice call on the earpiece: the route the screen shows
     is the route the engine gets, and both start from the same value */
  bool _speaker;
  bool _cameraOn = true;
  bool _ended = false;

  CallSession({required this.ticket, required this.selfUid})
      : _speaker = ticket.isVideo;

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
  Widget? remoteView({Key? key}) =>
      _remote.value ? const SizedBox(key: Key('fake-remote')) : null;

  @override
  Widget? localView({Key? key}) =>
      video ? const SizedBox(key: Key('fake-local')) : null;

  @override
  Future<void> dispose() async => calls.add('dispose');
}
