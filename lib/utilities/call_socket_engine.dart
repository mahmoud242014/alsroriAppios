import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;

import 'call_engine.dart';
import 'call_socket.dart';
import 'chat_socket.dart' show chatPush;
import 'live_mesh_rtc.dart';
import 'live_socket.dart';

/// [CallEngine] on the site's own server: offer, answer and ICE over the socket, media
/// straight between the two phones, no Agora anywhere.
///
/// It is the app's half of what alsrori-rtc.js already does on the website, and it sits
/// behind the same interface the call screens were built against, so nothing in the
/// screens changes.
///
/// Kept behind [socketCallsEnabled] until a real two-phone call is proven: the signalling
/// is tested against the server code, the media is not, and a call that connects and
/// carries no picture is worse than the Agora path it replaces.
/// The ICE servers every call is offered.
///
/// The site ships this exact public STUN list on every page (`window.ALR_RTC_ICE` in the site's
/// home page, refreshed from `includes/ajax/chat/rtc_ice.php`), and its own comment says what
/// that buys: a call connects on the same network and fails across NAT. Public STUN alone is not
/// enough for phone networks, so a TURN entry goes here before calls leave Agora. One list, one
/// place, so the app and the site cannot drift apart on it.
List<Map<String, dynamic>> callIceServers = <Map<String, dynamic>>[
  {'urls': 'stun:stun.l.google.com:19302'},
  {'urls': 'stun:stun1.l.google.com:19302'},
  {'urls': 'stun:stun.cloudflare.com:3478'},
];

class SocketCallEngine implements CallEngine {
  SocketCallEngine({LiveSocket? socket}) : _socket = socket;

  final LiveSocket? _socket;

  SocketCall? _call;
  rtc.MediaStream? _media;
  rtc.RTCVideoRenderer? _localRenderer;
  rtc.RTCVideoRenderer? _remoteRenderer;
  final _remotePresent = ValueNotifier<bool>(false);
  bool _video = true;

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
    _video = video;
    if (peerUid.isEmpty) {
      throw StateError('a socket call needs the other person');
    }
    final socket = _socket ?? chatPush?.socket ?? LiveSocket();
    await socket.connect();
    final call = SocketCall(
      socket: socket,
      peerFactory: rtcPeerFactory,
      getMedia: _getMedia,
      iceServers: callIceServers,
    );
    _call = call;
    call.remoteStreams.listen((stream) {
      _remotePresent.value = true;
      final renderer = _remoteRenderer;
      if (renderer != null && stream is rtc.MediaStream) {
        renderer.srcObject = stream;
      }
    });
    if (incoming) {
      await call.answerWhenOffered();
    } else {
      await call.start(uid: peerUid, id: callId, video: video);
    }
  }

  Future<Object?> _getMedia(bool video) async {
    final stream = await rtc.navigator.mediaDevices.getUserMedia({
      'audio': true,
      'video': video
          ? {
              'facingMode': 'user',
              'width': {'ideal': 720},
              'height': {'ideal': 1280},
              'frameRate': {'ideal': 20},
            }
          : false,
    });
    _media = stream;
    if (video) {
      final renderer = _localRenderer ??= rtc.RTCVideoRenderer();
      await renderer.initialize();
      renderer.srcObject = stream;
    }
    return stream;
  }

  @override
  Future<void> leave() async {
    _call?.hangup();
    await _stopMedia();
  }

  @override
  Future<void> dispose() async {
    await leave();
    await _call?.dispose();
    _call = null;
    await _localRenderer?.dispose();
    await _remoteRenderer?.dispose();
    _localRenderer = null;
    _remoteRenderer = null;
    _remotePresent.dispose();
  }

  Future<void> _stopMedia() async {
    final media = _media;
    _media = null;
    if (media == null) return;
    for (final track in media.getTracks()) {
      try {
        await track.stop();
      } catch (_) {}
    }
    try {
      await media.dispose();
    } catch (_) {}
  }

  @override
  Future<void> setMuted(bool muted) async => _call?.setMuted(muted);

  @override
  Future<void> setSpeaker(bool on) async {
    try {
      await rtc.Helper.setSpeakerphoneOn(on);
    } catch (_) {/* a platform without a speaker route keeps its default */}
  }

  @override
  Future<void> setCameraEnabled(bool on) async => _call?.setCameraEnabled(on);

  @override
  Future<void> switchCamera() async {
    final media = _media;
    if (media == null) return;
    for (final track in media.getVideoTracks()) {
      try {
        await rtc.Helper.switchCamera(track);
      } catch (_) {}
    }
  }

  @override
  Widget? remoteView({Key? key}) {
    final renderer = _remoteRenderer ??= rtc.RTCVideoRenderer();
    _prepare(renderer);
    return rtc.RTCVideoView(
      renderer,
      key: key,
      objectFit: rtc.RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
    );
  }

  @override
  Widget? localView({Key? key}) {
    if (!_video) return null;
    final renderer = _localRenderer ??= rtc.RTCVideoRenderer();
    _prepare(renderer);
    return rtc.RTCVideoView(
      renderer,
      key: key,
      mirror: true,
      objectFit: rtc.RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
    );
  }

  void _prepare(rtc.RTCVideoRenderer renderer) {
    /* initialize is async and idempotent enough for a rebuild: a renderer that is already
       initialized ignores this, and one that fails simply shows nothing rather than throwing
       inside build */
    renderer.initialize().catchError((_) {});
  }

  @override
  ValueListenable<bool> get remotePresent => _remotePresent;
}

/// Whether calls go over the site's own server. Off until a real two-phone call carries
/// picture and sound; the Agora engine stays the default until then.
bool socketCallsEnabled = false;

/// The factory the app uses, once the switch is on.
Future<CallEngine> Function() socketCallEngineFactory = () async => SocketCallEngine();
