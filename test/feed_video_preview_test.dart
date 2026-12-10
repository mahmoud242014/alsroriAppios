import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';
import 'package:visibility_detector/visibility_detector.dart';
import 'package:video_thumbnail/video_thumbnail.dart';
import 'package:alsrori_app/utilities/feed_video_focus.dart';
import 'package:alsrori_app/widgets/feed_video_preview.dart';

/// Records what the app asks the player to do. Simulated: no real decoding or network.
class _FakePlayer extends VideoPlayerPlatform {
  int next = 1;
  bool failCreate = false;
  final urls = <int, String>{};
  final volumes = <int, double>{};
  final looping = <int, bool>{};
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
    if (failCreate) throw StateError('no decoder');
    final id = next++;
    urls[id] = uri;
    playing[id] = false;
    final c = StreamController<VideoEvent>();
    _ctrl[id] = c;
    scheduleMicrotask(() => c.add(VideoEvent(
        eventType: VideoEventType.initialized,
        size: const Size(160, 90),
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
  Future<void> setVolume(int playerId, double volume) async { volumes[playerId] = volume; }
  @override
  Future<void> setLooping(int playerId, bool loop) async { looping[playerId] = loop; }
  @override
  Future<void> dispose(int playerId) async { disposed.add(playerId); playing[playerId] = false; }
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
  setUpAll(() {
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
  });

  setUp(() => FeedVideoFocus.instance.reset());

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 30; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await t.pump();
    }
  }

  testWidgets('a visible feed video autoplays muted and looping (GIF-like preview)', (t) async {
    final fake = _FakePlayer();
    VideoPlayerPlatform.instance = fake;
    await t.pumpWidget(const MaterialApp(
      home: Scaffold(body: FeedVideoPreview(videoUrl: 'http://x.test/v.mp4')),
    ));
    await settle(t);
    expect(fake.urls.values, contains('http://x.test/v.mp4'));
    final id = fake.urls.keys.first;
    expect(fake.volumes[id], 0.0, reason: 'feed previews stay muted');
    expect(fake.looping[id], isTrue);
    expect(fake.playing[id], isTrue, reason: 'autoplays while on screen');
    expect(find.byIcon(Icons.volume_off), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('scrolling the video off screen frees the player', (t) async {
    final fake = _FakePlayer();
    VideoPlayerPlatform.instance = fake;
    final ctrl = ScrollController();
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        /* a big cacheExtent keeps the video MOUNTED while fully off screen, so only
           the visibility callback can free its player (unmount would mask a miss) */
        body: ListView(controller: ctrl, cacheExtent: 2000, children: const [
          SizedBox(height: 400, child: FeedVideoPreview(videoUrl: 'http://x.test/v.mp4')),
          SizedBox(height: 2000),
        ]),
      ),
    ));
    await settle(t);
    expect(fake.urls, isNotEmpty);
    final id = fake.urls.keys.first;
    expect(fake.disposed, isNot(contains(id)));
    ctrl.jumpTo(700);
    await settle(t);
    expect(fake.disposed, contains(id), reason: 'an off-screen feed video must not hold a player');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a video that cannot load keeps the poster/icon state and never throws', (t) async {
    final fake = _FakePlayer()..failCreate = true;
    VideoPlayerPlatform.instance = fake;
    FeedVideoPreview.initTimeout = const Duration(milliseconds: 300);
    addTearDown(() => FeedVideoPreview.initTimeout = const Duration(seconds: 10));
    await t.pumpWidget(const MaterialApp(
      home: Scaffold(body: FeedVideoPreview(videoUrl: 'http://x.test/bad.mp4')),
    ));
    await settle(t);
    expect(t.takeException(), isNull);
    expect(find.byIcon(Icons.play_circle_fill), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a card that never shows does no poster work', (t) async {
    t.view.physicalSize = const Size(800, 1600);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    var posterCalls = 0;
    FeedVideoPreview.posterLoader = (url) async {
      posterCalls++;
      return null;
    };
    addTearDown(() => FeedVideoPreview.posterLoader = (url) =>
        VideoThumbnail.thumbnailFile(video: url, imageFormat: ImageFormat.JPEG, quality: 60));
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ListView(children: const [
          SizedBox(height: 3000),
          SizedBox(height: 400, child: FeedVideoPreview(videoUrl: 'http://x.test/lazy.mp4')),
        ]),
      ),
    ));
    await settle(t);
    expect(posterCalls, 0, reason: 'extracting a frame downloads the video; an offscreen card must not');
  });

  testWidgets('the poster is made once when the card shows and then reused', (t) async {
    t.view.physicalSize = const Size(800, 1600);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    var posterCalls = 0;
    FeedVideoPreview.posterLoader = (url) async {
      posterCalls++;
      return null;
    };
    addTearDown(() => FeedVideoPreview.posterLoader = (url) =>
        VideoThumbnail.thumbnailFile(video: url, imageFormat: ImageFormat.JPEG, quality: 60));
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Column(children: const [
          SizedBox(height: 400, child: FeedVideoPreview(videoUrl: 'http://x.test/shared.mp4')),
          SizedBox(height: 400, child: FeedVideoPreview(videoUrl: 'http://x.test/shared.mp4')),
        ]),
      ),
    ));
    await settle(t);
    expect(posterCalls, 1, reason: 'the second card with the same video reads the cached poster');
  });


  testWidgets('a slow poster load is not started twice while it is in flight', (t) async {
    t.view.physicalSize = const Size(800, 1600);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    var posterCalls = 0;
    final gate = Completer<String?>();
    FeedVideoPreview.posterLoader = (url) {
      posterCalls++;
      return gate.future;
    };
    addTearDown(() => FeedVideoPreview.posterLoader = (url) =>
        VideoThumbnail.thumbnailFile(video: url, imageFormat: ImageFormat.JPEG, quality: 60));
    final sc = ScrollController();
    addTearDown(sc.dispose);
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ListView(controller: sc, children: const [
          SizedBox(height: 200),
          SizedBox(height: 400, child: FeedVideoPreview(videoUrl: 'http://x.test/slow.mp4')),
          SizedBox(height: 2000),
        ]),
      ),
    ));
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    sc.jumpTo(1200); /* the card leaves the screen while the poster is still loading */
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
    sc.jumpTo(0); /* and comes back */
    await t.pump();
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    gate.complete(null);
    await settle(t);
    expect(posterCalls, 1, reason: 'each extra visibility tick must not start another download');
  });


  testWidgets('only the card nearest the middle plays when two are on screen', (t) async {
    t.view.physicalSize = const Size(824, 1688);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final fake = _FakePlayer();
    VideoPlayerPlatform.instance = fake;
    final ctrl = ScrollController();
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ListView(controller: ctrl, children: const [
          SizedBox(height: 600, child: FeedVideoPreview(videoUrl: 'http://x.test/first.mp4')),
          SizedBox(height: 600, child: FeedVideoPreview(videoUrl: 'http://x.test/second.mp4')),
        ]),
      ),
    ));
    await settle(t);
    final first = fake.urls.entries.firstWhere((e) => e.value.endsWith('first.mp4')).key;
    expect(fake.playing[first], isTrue, reason: 'the card in view plays');

    /* scroll so the second card fills the screen while the first still has a slice on it */
    ctrl.jumpTo(350);
    await settle(t);
    final second = fake.urls.entries.firstWhere((e) => e.value.endsWith('second.mp4')).key;
    expect(fake.playing[second], isTrue, reason: 'the card now in the middle plays');
    expect(fake.playing[first], isFalse,
        reason: 'the card scrolled past must stop instead of playing on behind it');
    expect(fake.disposed, isNot(contains(first)),
        reason: 'a paused card keeps its player so scrolling back is instant');

    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a card the user has not reached never starts', (t) async {
    t.view.physicalSize = const Size(824, 1688);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final fake = _FakePlayer();
    VideoPlayerPlatform.instance = fake;
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ListView(cacheExtent: 2000, children: const [
          SizedBox(height: 600),
          /* its top 244 px are on screen at the bottom edge: the user has not got here yet */
          SizedBox(height: 600, child: FeedVideoPreview(videoUrl: 'http://x.test/below.mp4')),
        ]),
      ),
    ));
    await settle(t);
    expect(fake.urls.values.where((u) => u.endsWith('below.mp4')), isEmpty,
        reason: 'a card at the bottom edge must not start before the user scrolls to it');
    await t.pumpWidget(const SizedBox());
  });
}
