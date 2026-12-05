import 'dart:async';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_image_mock/network_image_mock.dart';
import 'package:video_player/video_player.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import 'package:alsrori_app/screens/feed/reels_screen.dart';

/// Reel first-frame behaviour.
///
/// The reel's video only exists after its controller initialises, which is a network round trip.
/// While that runs the page must show the reel's thumbnail (or the branded gradient when the reel
/// has no thumbnail), never a bare black frame, and the video must replace it once it is ready.
class _SlowPlayer extends VideoPlayerPlatform {
  int next = 1;
  final _ctrl = <int, StreamController<VideoEvent>>{};

  /// Emits the initialized event for every controller created so far, exactly when the test says so.
  void completeAll() {
    for (final c in _ctrl.values) {
      if (c.isClosed) continue;
      c.add(VideoEvent(
          eventType: VideoEventType.initialized,
          size: const Size(100, 200),
          duration: const Duration(seconds: 10)));
    }
  }

  @override
  Future<void> init() async {}
  @override
  Future<int?> create(DataSource d) async => _make();
  @override
  Future<int?> createWithOptions(VideoCreationOptions o) async => _make();
  int _make() {
    final id = next++;
    _ctrl[id] = StreamController<VideoEvent>();
    return id;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int id) => _ctrl[id]!.stream;
  @override
  Future<void> play(int id) async {}
  @override
  Future<void> pause(int id) async {}
  @override
  Future<void> dispose(int id) async {
    await _ctrl[id]?.close();
  }

  @override
  Future<void> setLooping(int id, bool l) async {}
  @override
  Future<void> setVolume(int id, double v) async {}
  @override
  Future<void> seekTo(int id, Duration p) async {}
  @override
  Future<Duration> getPosition(int id) async => Duration.zero;
  @override
  Future<void> setPlaybackSpeed(int id, double s) async {}
  @override
  Widget buildView(int id) => const SizedBox();
}

Map<String, dynamic> _reel(int n, {String thumb = ''}) => {
      'post_id': '$n',
      'post_type': 'reel',
      'text_plain': 'reel $n',
      'post_author_name': 'A',
      'post_author_picture': '',
      'reactions_total_count': 0,
      'comments': '0',
      'i_react': false,
      'reel': {'source': 'https://example.invalid/r$n.mp4', 'thumbnail': thumb},
    };

Future<void> _pump(WidgetTester t, {Duration advance = Duration.zero}) async {
  await t.runAsync(() => Future.delayed(advance));
  for (var i = 0; i < 4; i++) {
    await t.pump(const Duration(milliseconds: 50));
    t.takeException();
  }
}

Future<void> _drain(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  for (var i = 0; i < 12; i++) {
    await t.pump(const Duration(seconds: 1));
  }
  t.takeException();
}

void main() {
  setUp(() {
    VideoPlayerPlatform.instance = _SlowPlayer();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync().path,
    );
    debugReelsApi = (endpoint, query) async => {
          'statusCode': 200,
          'body': {
            'data': [_reel(1, thumb: 'https://example.invalid/thumb1.jpg')],
            'has_more': false,
          },
        };
  });

  testWidgets('the reel shows its thumbnail until the video is ready, then the video', (t) async {
    t.view.physicalSize = const Size(600, 1200);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await mockNetworkImagesFor(() async {
      await t.pumpWidget(const ProviderScope(child: MaterialApp(home: ReelsScreen())));
      await _pump(t);
      final poster = find.byWidgetPredicate(
          (w) => w is CachedNetworkImage && w.imageUrl.contains('thumb1'));
      expect(find.byType(VideoPlayer), findsNothing, reason: 'the controller has not initialised yet');
      expect(poster, findsWidgets, reason: 'a black frame while the video loads reads as a slow reel');
      /* the video lands and replaces the poster */
      (VideoPlayerPlatform.instance as _SlowPlayer).completeAll();
      await _pump(t, advance: const Duration(milliseconds: 50));
      expect(find.byType(VideoPlayer), findsWidgets);
      expect(poster, findsNothing);
    });
    await _drain(t);
  });

  testWidgets('a reel with no thumbnail shows the branded placeholder while it loads', (t) async {
    debugReelsApi = (endpoint, query) async => {
          'statusCode': 200,
          'body': {
            'data': [_reel(1)],
            'has_more': false,
          },
        };
    t.view.physicalSize = const Size(600, 1200);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await mockNetworkImagesFor(() async {
      await t.pumpWidget(const ProviderScope(child: MaterialApp(home: ReelsScreen())));
      await _pump(t);
      expect(find.byIcon(Icons.play_circle_outline), findsWidgets,
          reason: 'without a thumbnail the page must still show something while the video loads');
      expect(find.byType(VideoPlayer), findsNothing);
      (VideoPlayerPlatform.instance as _SlowPlayer).completeAll();
      await _pump(t, advance: const Duration(milliseconds: 50));
      expect(find.byType(VideoPlayer), findsWidgets);
    });
    await _drain(t);
  });
}
