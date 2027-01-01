import 'dart:async';
import 'dart:io';

import 'package:agora_rtc_engine/agora_rtc_engine.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'live_api.dart';

/// What the live screens need from a real-time engine, and nothing else.
///
/// The rooms were built against this shape before any engine existed, and the Agora implementation
/// below is the only place the SDK is named. Tests use [FakeLiveEngine], so a room or a studio can
/// be checked without a device, a network or a token.
abstract class LiveEngine {
  /// Joins the room's channel as its broadcaster (the host) or as a viewer.
  Future<void> join({required LiveCredentials credentials, required bool host});

  Future<void> leave();
  Future<void> setMuted(bool muted);

  /// The look on this phone's own camera: '' is the camera as it is. The site's browser applies its
  /// looks to the frames it publishes; the phone asks the SDK for the nearest thing it ships.
  Future<void> setLook(String look) async {}
  Future<void> setCameraEnabled(bool on);
  Future<void> switchCamera();

  /// Whether the microphone and the camera are actually on, read from the tracks themselves. The
  /// screens draw their buttons from this, not from the last tap: a control that only changed a
  /// local flag lit up red while the track kept sending.
  ///
  /// They answer "on" by default so an engine written before them - and every test fake - keeps
  /// compiling and keeps its old behaviour.
  bool get micOn => true;
  bool get cameraOn => true;

  /// The room's picture: the host's stream, once they are in the channel.
  Widget? remoteView({Key? key});

  /// This phone's own camera. Null while it is not publishing: a viewer, or a guest whose host has
  /// not approved them yet.
  Widget? localView({Key? key});

  /// True while this phone publishes into the room's channel: the host always, and a guest from
  /// the moment the host approves them.
  bool get publishing;

  /// A guest takes the stage: the same room, now publishing too, which is how the host's room
  /// receives the guest's camera. The site's rule is that an approved guest publishes without
  /// being asked twice, so this is called on approval.
  Future<void> startPublishing();

  /// Off the stage: stop publishing and keep watching. The room does not end.
  Future<void> stopPublishing();

  ValueListenable<bool> get remotePresent;

  /// The picture's own width over its height, so the room can be shaped to it.
  ValueListenable<double?> get streamAspect;

  /// A frame as base64 JPEG, or empty when it cannot be taken. `uid` names whose picture: the
  /// local one by default, or another uid's when the caller is watching someone else.
  Future<String> captureCover({int uid});

  Future<void> dispose();
}

/// Builds the engine. A test swaps this for one that returns [FakeLiveEngine].
Future<LiveEngine> Function() createLiveEngine = () async => AgoraLiveEngine();

/// Agora, live-broadcasting profile: one host publishes, everyone else subscribes.
class AgoraLiveEngine implements LiveEngine {
  RtcEngine? _engine;
  int _remoteUid = 0;
  int _localUid = 0;
  final ValueNotifier<bool> _remote = ValueNotifier<bool>(false);
  final ValueNotifier<double?> _aspect = ValueNotifier<double?>(null);
  bool _host = false;
  bool _publishing = false;
  String _channel = '';
  Completer<String>? _snapshot;

  @override
  ValueListenable<bool> get remotePresent => _remote;

  @override
  ValueListenable<double?> get streamAspect => _aspect;

  Future<RtcEngine> _init(String appId) async {
    final existing = _engine;
    if (existing != null) return existing;
    final engine = createAgoraRtcEngine();
    _engine = engine;
    await engine.initialize(RtcEngineContext(appId: appId));
    engine.registerEventHandler(RtcEngineEventHandler(
      onUserJoined: (connection, uid, elapsed) {
        /* in a live room the only other publisher is the host */
        if (uid == _localUid) return;
        debugPrint('live: remote uid=$uid joined room=$_channel');
        _remoteUid = uid;
        _remote.value = true;
      },
      onUserOffline: (connection, uid, reason) {
        if (uid == _remoteUid) {
          _remoteUid = 0;
          _remote.value = false;
        }
      },
      onVideoSizeChanged: (connection, sourceType, uid, width, height, rotation) {
        if (width > 0 && height > 0) _aspect.value = width / height;
      },
      onError: (err, msg) => debugPrint('live: agora error $err ($msg) room=$_channel'),
      /* a cover is taken with takeSnapshot, which answers here rather than returning a path */
      onSnapshotTaken: (connection, uid, filePath, width, height, errCode) {
        final waiting = _snapshot;
        if (waiting == null || waiting.isCompleted) return;
        if (errCode != 0 || filePath.isEmpty) {
          waiting.complete('');
          return;
        }
        File(filePath).readAsBytes().then((b) {
          waiting.complete(b.isEmpty ? '' : LiveApi.coverFromJpegBytes(b));
        }).catchError((Object _) {
          waiting.complete('');
        });
      },
    ));
    await engine.setChannelProfile(ChannelProfileType.channelProfileLiveBroadcasting);
    return engine;
  }

  @override
  Future<void> join({required LiveCredentials credentials, required bool host}) async {
    if (!credentials.isUsable) throw StateError('live room without a channel or an app id');
    /* The token is bound to the site's own uid, channel and app id. Joining as 0 or as anything the
       app made up gets a token error that looks exactly like a room that will not open. */
    if (int.tryParse(credentials.uid) == null) {
      throw StateError('live room without a numeric uid from the site: ${credentials.uid}');
    }
    _host = host;
    _publishing = host;
    _channel = credentials.channel;
    final engine = await _init(credentials.appId);
    await engine.setClientRole(
        role: host ? ClientRoleType.clientRoleBroadcaster : ClientRoleType.clientRoleAudience);
    if (host) {
      await engine.enableVideo();
      /* The picture the viewers get is the camera's own, never a mirror of it. The mirror the host
         wants belongs to his preview only, and it is applied to that widget (see localView), so it
         can never reach the published frame and flip real writing in the scene. */
      await engine.setLocalVideoMirrorMode(VideoMirrorModeType.videoMirrorModeDisabled);
      await engine.startPreview();
    }
    final joined = Completer<void>();
    ErrorCodeType? firstError;
    engine.registerEventHandler(RtcEngineEventHandler(
      onJoinChannelSuccess: (connection, elapsed) {
        _localUid = connection.localUid ?? _localUid;
        debugPrint('live: joined room=$_channel uid=$_localUid in ${elapsed}ms');
        if (!joined.isCompleted) joined.complete();
      },
      onError: (err, msg) {
        if (!joined.isCompleted) {
          firstError = err;
          joined.complete();
        }
      },
    ));
    await engine.joinChannel(
      token: credentials.token,
      channelId: credentials.channel,
      uid: int.parse(credentials.uid),
      options: ChannelMediaOptions(
        channelProfile: ChannelProfileType.channelProfileLiveBroadcasting,
        clientRoleType:
            host ? ClientRoleType.clientRoleBroadcaster : ClientRoleType.clientRoleAudience,
        publishCameraTrack: host,
        publishMicrophoneTrack: host,
        autoSubscribeAudio: true,
        autoSubscribeVideo: true,
      ),
    );
    await joined.future.timeout(
      const Duration(seconds: 12),
      onTimeout: () => throw StateError('the live did not join within 12 seconds'),
    );
    if (firstError != null) {
      /* the SDK's own code is the only thing that says why a publish failed: keep it in the log
         rather than in the sentence a host reads */
      debugPrint('live: join refused by agora: $firstError room=$_channel host=$_host');
      throw StateError('agora refused the join: $firstError');
    }
  }

  @override
  bool get publishing => _publishing;

  @override
  Future<void> startPublishing() async {
    final engine = _engine;
    if (engine == null || _publishing) return;
    await engine.setClientRole(role: ClientRoleType.clientRoleBroadcaster);
    await engine.enableVideo();
    await engine.startPreview();
    await engine.muteLocalVideoStream(false);
    await engine.updateChannelMediaOptions(ChannelMediaOptions(
      channelProfile: ChannelProfileType.channelProfileLiveBroadcasting,
      clientRoleType: ClientRoleType.clientRoleBroadcaster,
      publishCameraTrack: true,
      publishMicrophoneTrack: true,
      autoSubscribeAudio: true,
      autoSubscribeVideo: true,
    ));
    _publishing = true;
  }

  @override
  Future<void> stopPublishing() async {
    final engine = _engine;
    if (engine == null || !_publishing) return;
    await engine.updateChannelMediaOptions(ChannelMediaOptions(
      channelProfile: ChannelProfileType.channelProfileLiveBroadcasting,
      clientRoleType: ClientRoleType.clientRoleAudience,
      publishCameraTrack: false,
      publishMicrophoneTrack: false,
      autoSubscribeAudio: true,
      autoSubscribeVideo: true,
    ));
    await engine.setClientRole(role: ClientRoleType.clientRoleAudience);
    _publishing = false;
  }

  @override
  Future<void> leave() async {
    try {
      await _engine?.leaveChannel();
    } catch (_) {/* leaving a channel we never joined is not worth showing */}
    _remoteUid = 0;
    _remote.value = false;
    _aspect.value = null;
    _publishing = false;
  }

  /* Agora's engine takes mute calls rather than answering questions, so the state this class
     reports is the state it was last told to be in */
  bool _mic = true;
  bool _camera = true;

  @override
  Future<void> setMuted(bool muted) async {
    _mic = !muted;
    await _engine?.muteLocalAudioStream(muted);
  }

  @override
  Future<void> setCameraEnabled(bool on) async {
    _camera = on;
    await _engine?.muteLocalVideoStream(!on);
  }

  @override
  Future<void> switchCamera() async => _engine?.switchCamera();

  /// The camera's own look, from what this SDK ships: the four settings the owner asked for, all
  /// built from the beauty options (smoothing and lightening). The site's browser looks are made of
  /// colour maths the SDK has no route for in this version, and inventing one would promise a look
  /// the phone cannot produce.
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

  bool get micOn => _mic;

  @override
  bool get cameraOn => _camera;

  @override
  Widget? remoteView({Key? key}) {
    if (_engine == null || _remoteUid == 0) return null;
    return AgoraVideoView(
      key: key,
      controller: VideoViewController.remote(
        rtcEngine: _engine!,
        /* never mirrored: the host's own preview is flipped locally, and a mirror on this side
           would show the guest a reversed room on top of it */
        canvas: VideoCanvas(
            uid: _remoteUid, mirrorMode: VideoMirrorModeType.videoMirrorModeDisabled),
        connection: RtcConnection(channelId: _channel, localUid: _localUid),
        useAndroidSurfaceView: true,
      ),
    );
  }

  @override
  Widget? localView({Key? key}) {
    if (_engine == null || !_publishing) return null;
    /* the host's own preview reads like a mirror; the frame leaving the phone does not. Flipping the
       widget (not the frame) is the whole difference. */
    /* one mirror, in one place: the canvas is explicitly unmirrored and the Transform is the whole
       of the flip. Before this the SDK's own default mirror was on as well, so the host's preview
       was flipped twice - it looked right, and it told the host nothing about what the guest saw. */
    return Transform(
      key: key,
      alignment: Alignment.center,
      transform: Matrix4.identity()..scale(-1.0, 1.0, 1.0),
      child: AgoraVideoView(
        controller: VideoViewController(
          rtcEngine: _engine!,
          canvas: const VideoCanvas(uid: 0, mirrorMode: VideoMirrorModeType.videoMirrorModeDisabled),
        ),
      ),
    );
  }

  @override
  Future<String> captureCover({int uid = 0}) async {
    final engine = _engine;
    if (engine == null) return '';
    final path =
        '${Directory.systemTemp.path}/alr_live_cover_${DateTime.now().millisecondsSinceEpoch}.jpg';
    final waiting = Completer<String>();
    _snapshot = waiting;
    try {
      await engine.takeSnapshot(uid: uid, filePath: path);
      /* the callback can take a frame or two; no answer is no cover, never a stuck studio */
      return await waiting.future.timeout(const Duration(seconds: 4), onTimeout: () => '');
    } catch (_) {
      /* no cover is better than a wrong one: the site starts the live without it */
      return '';
    } finally {
      _snapshot = null;
    }
  }

  @override
  Future<void> dispose() async {
    final e = _engine;
    _engine = null;
    try {
      await e?.leaveChannel();
      await e?.release();
    } catch (_) {/* a released engine throwing on the way out changes nothing */}
    _remote.dispose();
    _aspect.dispose();
  }
}

/// A stand-in engine for tests: it records what it was asked to do and never touches a network.
class FakeLiveEngine implements LiveEngine {
  final List<String> calls = [];
  final ValueNotifier<bool> _remote = ValueNotifier<bool>(false);
  final ValueNotifier<double?> _aspect = ValueNotifier<double?>(null);
  bool host = false;
  bool _publishing = false;
  String channel = '';
  bool joined = false;

  @override
  ValueListenable<bool> get remotePresent => _remote;

  @override
  ValueListenable<double?> get streamAspect => _aspect;

  void arrive({double? aspect}) {
    _remote.value = true;
    if (aspect != null) _aspect.value = aspect;
  }

  @override
  Future<void> join({required LiveCredentials credentials, required bool host}) async {
    this.host = host;
    _publishing = host;
    channel = credentials.channel;
    joined = true;
    calls.add('join:${host ? 'host' : 'viewer'}:${credentials.channel}');
  }

  @override
  Future<void> leave() async {
    _publishing = false;
    calls.add('leave');
  }

  @override
  Future<void> setMuted(bool muted) async => calls.add('muted:$muted');

  @override
  Future<void> setLook(String look) async => calls.add('look:$look');

  @override
  Future<void> setCameraEnabled(bool on) async => calls.add('camera:$on');

  @override
  Future<void> switchCamera() async => calls.add('flip');

  bool mic = true, camera = true;
  @override
  bool get micOn => mic;
  @override
  bool get cameraOn => camera;

  @override
  Widget? remoteView({Key? key}) => _remote.value ? const SizedBox(key: Key('fake-live-remote')) : null;

  @override
  bool get publishing => _publishing;

  @override
  Future<void> startPublishing() async {
    _publishing = true;
    calls.add('publish:on');
  }

  @override
  Future<void> stopPublishing() async {
    _publishing = false;
    calls.add('publish:off');
  }

  @override
  Widget? localView({Key? key}) =>
      _publishing ? const SizedBox(key: Key('fake-live-local')) : null;

  @override
  Future<String> captureCover({int uid = 0}) async => 'Y292ZXI=';

  @override
  Future<void> dispose() async {
    calls.add('dispose');
    _remote.dispose();
    _aspect.dispose();
  }
}
