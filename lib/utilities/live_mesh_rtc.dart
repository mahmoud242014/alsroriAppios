import 'dart:async';

import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;

import 'live_mesh.dart';

/// [LivePeer] on flutter_webrtc: the only file in the app that knows the plugin's name.
///
/// Everything here is a direct translation of what the site's browser client does with
/// the same primitives, with one deliberate difference: the bitrate cap is applied on
/// every video sender before and after negotiation, and a failure to apply it never
/// takes the call down - a picture that is too big is better than no picture.
class RtcLivePeer implements LivePeer {
  RtcLivePeer(this.iceServers, {this.videoTracksOnly = false});

  final List<Map<String, dynamic>> iceServers;
  final bool videoTracksOnly;

  rtc.RTCPeerConnection? _pc;
  Future<rtc.RTCPeerConnection>? _connecting;
  void Function(Object stream)? _onStream;
  void Function(Map<String, dynamic> candidate)? _onIce;
  void Function(String state)? _onConnection;
  void Function(String state)? _onConnectionState;
  String? _localSdp;
  bool _hasRemote = false;
  bool _closed = false;

  Future<rtc.RTCPeerConnection> _connection() {
    if (_closed) return Future.error(StateError('RTC peer closed'));
    final existing = _pc;
    if (existing != null) return Future.value(existing);
    return _connecting ??= _createConnection();
  }

  Future<rtc.RTCPeerConnection> _createConnection() async {
    final pc = await rtc.createPeerConnection({
      'iceServers': iceServers,
      'sdpSemantics': 'unified-plan',
    });
    if (_closed) {
      await pc.close();
      throw StateError('RTC peer closed');
    }
    pc.onIceCandidate = (rtc.RTCIceCandidate candidate) {
      if (candidate.candidate == null) return;
      _onIce?.call({
        'candidate': candidate.candidate,
        'sdpMid': candidate.sdpMid,
        'sdpMLineIndex': candidate.sdpMLineIndex,
      });
    };
    pc.onTrack = (rtc.RTCTrackEvent event) {
      if (videoTracksOnly && event.track.kind != 'video') return;
      final stream = event.streams.isNotEmpty ? event.streams.first : null;
      if (stream != null) _onStream?.call(stream);
    };
    pc.onConnectionState = (rtc.RTCPeerConnectionState state) {
      _onConnectionState?.call(state.toString().split('.').last);
    };
    pc.onIceConnectionState = (rtc.RTCIceConnectionState state) {
      /* the plugin's enum as a plain word: connected, disconnected, failed, closed. What to do
         about each is the caller's decision, not this file's. */
      _onConnection?.call(state.toString().split('.').last);
    };
    _pc = pc;
    return pc;
  }

  /// Watch the connection itself, so a call can survive the network changing under it.
  void onConnectionState(void Function(String state) handler) {
    _onConnection = handler;
  }

  /// Watch the peer connection as a whole, which is what "the media is flowing" means; the ICE
  /// state alone can read `connected` on a pair that never carries a packet.
  void onPeerConnectionState(void Function(String state) handler) {
    _onConnectionState = handler;
  }

  /// The candidate pair the connection picked. Read from the platform's own stats: a pair that is
  /// nominated and succeeded, then the type of its local candidate. Empty when there is none yet.
  /// Not on [LivePeer]: the diagnostics panel is the only reader, and a fake peer has no stats.
  Future<String> selectedPairType() async {
    final pc = _pc;
    if (pc == null) return '';
    try {
      final reports = await pc.getStats();
      final byId = <String, Map<String, Object?>>{};
      for (final report in reports) {
        byId[report.id] = <String, Object?>{'type': report.type, ...report.values};
      }
      String? localId;
      for (final entry in byId.values) {
        if (entry['type'] != 'candidate-pair') continue;
        final selected = entry['selected'] == true || entry['nominated'] == true;
        final state = '${entry['state'] ?? ''}';
        if (!selected && state != 'succeeded') continue;
        localId = '${entry['localCandidateId'] ?? ''}';
        if (localId.isNotEmpty) break;
      }
      if (localId == null || localId.isEmpty) return '';
      final local = byId[localId];
      return '${local?['candidateType'] ?? ''}';
    } catch (_) {
      return '';
    }
  }

  /// A fresh offer with new ICE credentials: what reconnects a call after the network under it
  /// changed. The caller sends the returned SDP to the other side as a new offer.
  Future<String> restartIceOffer() async {
    final pc = await _connection();
    final offer = await pc.createOffer({'iceRestart': true});
    await pc.setLocalDescription(offer);
    _localSdp = offer.sdp;
    return offer.sdp ?? '';
  }

  @override
  Future<String> createOffer() async {
    final pc = await _connection();
    final description = await pc.createOffer({
      'offerToReceiveAudio': true,
      'offerToReceiveVideo': true,
    });
    return description.sdp ?? '';
  }

  @override
  Future<String> createAnswer() async {
    final pc = await _connection();
    final description = await pc.createAnswer();
    return description.sdp ?? '';
  }

  @override
  Future<void> setLocal(String sdp, {required String type}) async {
    final pc = await _connection();
    await pc.setLocalDescription(rtc.RTCSessionDescription(sdp, type));
    _localSdp = sdp;
  }

  @override
  Future<void> setRemote(String sdp, {required String type}) async {
    final pc = await _connection();
    await pc.setRemoteDescription(rtc.RTCSessionDescription(sdp, type));
    _hasRemote = true;
  }

  @override
  String? get localSdp => _localSdp;

  @override
  bool get hasRemote => _hasRemote;

  @override
  Future<void> addIce(Map<String, dynamic> candidate) async {
    final pc = await _connection();
    await pc.addCandidate(rtc.RTCIceCandidate(
      candidate['candidate'] as String?,
      candidate['sdpMid'] as String?,
      candidate['sdpMLineIndex'] as int?,
    ));
  }

  @override
  Future<void> addLocalTracks(Object stream) async {
    if (stream is! rtc.MediaStream) return;
    final pc = await _connection();
    for (final track in stream.getTracks()) {
      await pc.addTrack(track, stream);
    }
  }

  @override
  Future<void> capVideoBitrate(int bitsPerSecond) async {
    final pc = _pc;
    if (pc == null) return;
    try {
      final senders = await pc.getSenders();
      for (final sender in senders) {
        if (sender.track?.kind != 'video') continue;
        try {
          final params = sender.parameters;
          if (params.encodings == null || params.encodings!.isEmpty) {
            params.encodings = [rtc.RTCRtpEncoding()];
          }
          for (final encoding in params.encodings!) {
            encoding.maxBitrate = bitsPerSecond;
          }
          await sender.setParameters(params);
        } catch (_) {/* a sender that will not take a cap keeps working */}
      }
    } catch (_) {/* no senders yet: the mesh caps again after negotiation */}
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    final pc = _pc;
    _pc = null;
    try {
      await pc?.close();
    } catch (_) {}
  }

  @override
  void onRemoteStream(void Function(Object stream) handler) => _onStream = handler;

  @override
  void onIce(void Function(Map<String, dynamic> candidate) handler) => _onIce = handler;
}

/// The factory the app hands to [LiveMesh].
LivePeer rtcPeerFactory(List<Map<String, dynamic>> iceServers) => RtcLivePeer(iceServers);
