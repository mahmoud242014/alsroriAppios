import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';
import 'package:alsrori_app/widgets/ad_video.dart';

/// Records init, volume and play calls. Simulated: no real decoding or network.
class _FakePlayer extends VideoPlayerPlatform {
  int next = 1;
  final volumes = <int, double>{};
  final urls = <int, String>{};
  final _ctrl = <int, StreamController<VideoEvent>>{};

  @override
  Future<void> init() async {}
  @override
  Future<int?> create(DataSource dataSource) async => _make(dataSource.uri ?? '');
  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async =>
      _make(options.dataSource.uri ?? '');
  int _make(String uri) {
    final id = next++;
    urls[id] = uri;
    final c = StreamController<VideoEvent>();
    _ctrl[id] = c;
    scheduleMicrotask(() => c.add(VideoEvent(
        eventType: VideoEventType.initialized,
        size: const Size(100, 200),
        duration: const Duration(seconds: 10))));
    return id;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => _ctrl[playerId]!.stream;
  @override
  Future<void> play(int playerId) async {}
  @override
  Future<void> pause(int playerId) async {}
  @override
  Future<void> setVolume(int playerId, double volume) async {
    volumes[playerId] = volume;
  }
  @override
  Future<void> setLooping(int playerId, bool looping) async {}
  @override
  Future<void> dispose(int playerId) async {}
  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}
  @override
  Future<void> seekTo(int playerId, Duration position) async {}
  @override
  Future<Duration> getPosition(int playerId) async => Duration.zero;
  @override
  Future<void> setMixWithOthers(bool mixWithOthers) async {}
  @override
  Widget buildView(int playerId) => const SizedBox();
  @override
  Widget buildViewWithOptions(VideoViewOptions options) => const SizedBox();
}

void main() {
  testWidgets('an ad video starts with sound on and shows the full creative (contain)', (t) async {
    final fake = _FakePlayer();
    VideoPlayerPlatform.instance = fake;
    await t.pumpWidget(const MaterialApp(
      home: Scaffold(body: AdVideo(url: 'http://x.test/ad.mp4', active: true)),
    ));
    for (var i = 0; i < 20 && fake.volumes.isEmpty; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(fake.volumes.values.single, 1.0, reason: 'the user asked for ad sound, not a muted start');
    for (var i = 0; i < 20 && find.byType(FittedBox).evaluate().isEmpty; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    final box = t.widget<FittedBox>(find.byType(FittedBox));
    expect(box.fit, BoxFit.contain,
        reason: 'the whole creative must be visible, letterboxed - cover crops landscape ads on a portrait phone');
  });
}
