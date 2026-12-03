import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_image_mock/network_image_mock.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';
import 'package:alsrori_app/providers/feed_provider.dart';
import 'package:alsrori_app/screens/feed/story_viewer_screen.dart';

/// Simulated player: no real decoding or network; position is scriptable.
class _FakePlayer extends VideoPlayerPlatform {
  int next = 1;
  Duration position = Duration.zero;
  final urls = <int, String>{};
  final playing = <int, bool>{};
  final disposed = <int>{};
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
    playing[id] = false;
    final c = StreamController<VideoEvent>();
    _ctrl[id] = c;
    scheduleMicrotask(() => c.add(VideoEvent(
        eventType: VideoEventType.initialized,
        size: const Size(90, 160),
        duration: const Duration(seconds: 10))));
    return id;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => _ctrl[playerId]!.stream;
  @override
  Future<void> play(int playerId) async { playing[playerId] = true; }
  @override
  Future<void> pause(int playerId) async { playing[playerId] = false; }
  @override
  Future<void> setVolume(int playerId, double volume) async {}
  @override
  Future<void> setLooping(int playerId, bool looping) async {}
  @override
  Future<void> dispose(int playerId) async { disposed.add(playerId); playing[playerId] = false; }
  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}
  @override
  Future<void> seekTo(int playerId, Duration p) async { position = p; }
  @override
  Future<Duration> getPosition(int playerId) async => position;
  @override
  Future<void> setMixWithOthers(bool mixWithOthers) async {}
  @override
  Widget buildView(int playerId) => const SizedBox();
  @override
  Widget buildViewWithOptions(VideoViewOptions options) => const SizedBox();
}

Map _group(List<Map> items) => {
      'name': 'Me',
      'photo': 'https://example.com/avatar.jpg',
      'is_me': false,
      'items': items,
    };

void main() {
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync().path,
    );
  });

  Future<void> settle(WidgetTester t, [int n = 10]) async {
    for (var i = 0; i < n; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 80)));
      /* advance fake time too: video_player polls position on a 500ms timer */
      await t.pump(const Duration(milliseconds: 200));
    }
  }

  testWidgets('a video story plays, and advancing to the next item happens when it ends', (t) async {
    final fake = _FakePlayer();
    VideoPlayerPlatform.instance = fake;
    /* CachedNetworkImage (cache_manager) escapes mockNetworkImagesFor entirely:
       swallow the avatar's image-resource errors, keep every other error fatal */
    final prev = FlutterError.onError;
    FlutterError.onError = (d) {
      final m = d.exceptionAsString();
      if (!m.contains('HttpClientRequest')) prev?.call(d);
    };
    addTearDown(() => FlutterError.onError = prev);
    await mockNetworkImagesFor(() async {
      await t.pumpWidget(ProviderScope(
        overrides: [storiesAdsProvider.overrideWithValue(const [])],
        child: MaterialApp(
          home: StoryViewerScreen(initialGroup: 0, groups: [
            _group([
              {'type': 'video', 'src': 'http://x.test/story.mp4', 'media_id': 5},
              {'type': 'photo', 'src': 'https://example.com/p.jpg', 'linkText': 'after the video', 'media_id': 6},
            ]),
          ]),
        ),
      ));
      await settle(t);
      expect(fake.urls.values, contains('http://x.test/story.mp4'));
      final id = fake.urls.keys.first;
      expect(fake.playing[id], isTrue, reason: 'a video story plays, it does not sit as a placeholder');
      expect(find.text('after the video'), findsNothing);
      /* reach the end: the viewer advances to the next item by itself */
      fake.position = const Duration(seconds: 10);
      await settle(t);
      expect(find.text('after the video'), findsOneWidget,
          reason: 'a finished video story advances like a finished photo');
      expect(fake.disposed, contains(id), reason: 'the old player is freed on advance');
      await t.pump(const Duration(seconds: 11)); /* flush the photo timer + player polls */
      await t.pumpWidget(const SizedBox());
      await t.pump();
    });
  });
}
