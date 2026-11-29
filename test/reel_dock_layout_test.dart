import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:alsrori_app/screens/main/main_screen.dart';
import 'package:alsrori_app/widgets/root_dock_overlay.dart';
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';
import 'package:alsrori_app/screens/feed/reels_screen.dart';

/// Records what the app asks the player to do. Simulated: no real decoding or network.
class FakePlayer extends VideoPlayerPlatform {
  int next = 1;
  final events = <String>[];
  final playing = <int, bool>{};
  final urls = <int, String>{};
  final disposed = <int>{};
  final _ctrl = <int, StreamController<VideoEvent>>{};

  int get alive => urls.keys.where((i) => !disposed.contains(i)).length;
  List<int> get playingNow => [
        for (final e in playing.entries)
          if (e.value && !disposed.contains(e.key)) e.key
      ];

  @override
  Future<void> init() async {}
  @override
  Future<int?> create(DataSource dataSource) async =>
      _make(dataSource.uri ?? '');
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
        size: const Size(100, 200),
        duration: const Duration(seconds: 10))));
    return id;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => _ctrl[playerId]!.stream;
  @override
  Future<void> play(int playerId) async {
    playing[playerId] = true;
    events.add('play $playerId');
  }

  @override
  Future<void> pause(int playerId) async {
    playing[playerId] = false;
    events.add('pause $playerId');
  }

  @override
  Future<void> dispose(int playerId) async {
    disposed.add(playerId);
    playing[playerId] = false;
    events.add('dispose $playerId');
  }

  @override
  Future<void> setLooping(int playerId, bool looping) async {}
  @override
  Future<void> setVolume(int playerId, double volume) async {}
  @override
  Future<void> seekTo(int playerId, Duration position) async {}
  @override
  Future<Duration> getPosition(int playerId) async => Duration.zero;
  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}
  @override
  Widget buildView(int playerId) => const SizedBox();
}

Map post(int n) => {
      'post_id': '$n',
      'post_type': 'reel',
      'text_plain': 'r$n',
      'post_author_name': 'A',
      'post_author_picture': '',
      'reactions_total_count': 0,
      'comments': '0',
      'i_react': false,
      'reel': {'source': 'https://example.invalid/r$n.mp4', 'thumbnail': ''},
    };

void main() {
  const sizes = {'phone_safe_390x844': [390.0, 844.0, 34.0], 'short_320x480': [320.0, 480.0, 0.0], 'tall_notch_414x896': [414.0, 896.0, 34.0]};
  late FakePlayer fake;
  setUp(() {
    fake = FakePlayer();
    VideoPlayerPlatform.instance = fake;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync().path,
    );
  });


  for (final e in sizes.entries) {
    testWidgets('reel ends above the floating dock, rail and caption stay in the video: ${e.key}', (t) async {
      final w = e.value[0], h = e.value[1], safe = e.value[2];
      t.view.physicalSize = Size(w, h);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final reserve = RootDockOverlay.barHeight + safe;
      final key = GlobalKey();
      await t.pumpWidget(ProviderScope(
          child: MediaQuery(
              data: MediaQueryData(size: Size(w, h), padding: EdgeInsets.only(bottom: safe), viewPadding: EdgeInsets.only(bottom: safe)),
              child: MaterialApp(
                  debugShowCheckedModeBanner: false,
                  home: RepaintBoundary(
                      key: key,
                      child: Stack(children: [
                        Positioned.fill(
                            child: Scaffold(
                                backgroundColor: Colors.black,
                                body: Padding(
                                    padding: EdgeInsets.only(bottom: reserve),
                                    child: Builder(builder: (c) => MediaQuery.removePadding(
                                        context: c,
                                        removeBottom: true,
                                        child: ReelPage(key: const ValueKey('r1'), post: post(1), active: true, visible: true, preload: false, muted: false, onToggleMute: () {})))))),
                        Positioned(
                            left: 0, right: 0, bottom: 0,
                            child: Padding(
                                padding: EdgeInsets.only(bottom: safe),
                                child: SizedBox(
                                    height: RootDockOverlay.barHeight,
                                    child: FloatingDock(activeIndex: 1, avatarUrl: null, onSelect: (_) {}, messagesCounter: '0', notificationsCounter: '0')))),
                      ])))))); 
      await t.pump();
      await t.pump();
      final dockTop = t.getTopLeft(find.byType(FloatingDock)).dy;
      final videoBottom = h - reserve;
      expect(find.byType(FloatingDock), findsOneWidget);
      expect(videoBottom, lessThanOrEqualTo(dockTop + 0.5), reason: 'video ends above the dock');
      for (final k in ['reel-like', 'reel-comment', 'reel-share', 'reel-playpause', 'reel-mute']) {
        final r = t.getRect(find.byKey(ValueKey(k)));
        expect(r.bottom, lessThanOrEqualTo(videoBottom), reason: '$k inside video');
        expect(r.top, greaterThanOrEqualTo(0), reason: '$k not above the screen');
      }
      final cap = t.getRect(find.text('r1'));
      expect(cap.bottom, lessThanOrEqualTo(videoBottom), reason: 'caption inside video');
      final bytes = await t.runAsync(() async {
        final b = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
        return (await (await b.toImage(pixelRatio: 2)).toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
      });
      File('/downloads/reel_dock_${e.key}.png').writeAsBytesSync(bytes!);
    });
  }
}
