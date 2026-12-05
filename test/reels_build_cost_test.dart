import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import 'package:alsrori_app/screens/feed/reels_screen.dart';

/// Speed measurement for the reels pager: how many reel pages a swipe costs.
///
/// The pager builds the next page early on purpose, so a swipe should build the page you land on
/// and the one after it - not the whole list.
class FakePlayer extends VideoPlayerPlatform {
  int next = 1;
  final urls = <int, String>{};
  final disposed = <int>{};
  final _ctrl = <int, StreamController<VideoEvent>>{};

  @override
  Future<void> init() async {}
  @override
  Future<int?> create(DataSource d) async => _make(d.uri ?? '');
  @override
  Future<int?> createWithOptions(VideoCreationOptions o) async =>
      _make(o.dataSource.uri ?? '');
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
  Stream<VideoEvent> videoEventsFor(int id) => _ctrl[id]!.stream;
  @override
  Future<void> play(int id) async {}
  @override
  Future<void> pause(int id) async {}
  @override
  Future<void> dispose(int id) async {
    disposed.add(id);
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

Map<String, dynamic> reel(int n) => {
      'post_id': '$n',
      'post_type': 'reel',
      'text_plain': 'reel $n',
      'post_author_name': 'A',
      'post_author_picture': '',
      'reactions_total_count': 0,
      'comments': '0',
      'i_react': false,
      'reel': {'source': 'https://example.invalid/r$n.mp4', 'thumbnail': ''},
    };

void main() {
  setUp(() {
    VideoPlayerPlatform.instance = FakePlayer();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync().path,
    );
    debugReelsApi = (endpoint, query) async => {
          'statusCode': 200,
          'body': {
            'data': [for (var i = 1; i <= 8; i++) reel(i)],
            'has_more': false,
          },
        };
  });

  testWidgets('swiping three reels builds the pages you touch and the next one, not the list',
      (t) async {
    t.view.physicalSize = const Size(600, 1200);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(const ProviderScope(child: MaterialApp(home: ReelsScreen())));
    for (var i = 0; i < 6; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await t.pump(const Duration(milliseconds: 100));
      t.takeException();
    }
    expect(find.byType(ReelPage), findsWidgets, reason: 'reels mounted');

    final log = <String>[];
    final original = debugPrint;
    debugPrint = (String? m, {int? wrapWidth}) => log.add(m ?? '');
    debugPrintRebuildDirtyWidgets = true;
    for (var i = 0; i < 3; i++) {
      await t.drag(find.byType(PageView), const Offset(0, -900));
      await t.pumpAndSettle();
    }
    debugPrintRebuildDirtyWidgets = false;
    debugPrint = original;
    final pageLines = log.where((l) => l.contains('ReelPage')).toList();
    final keys = <String>{
      for (final l in pageLines)
        for (final m in RegExp(r"ReelPage-\[<'([^']+)'>\]").allMatches(l)) m.group(1)!
    };
    final perKey = <String, int>{};
    for (final l in pageLines) {
      for (final m in RegExp(r"ReelPage-\[<'([^']+)'>\]").allMatches(l)) {
        perKey[m.group(1)!] = (perKey[m.group(1)!] ?? 0) + 1;
      }
    }
    final worst = perKey.isEmpty ? 0 : perKey.values.reduce((a, b) => a > b ? a : b);
    // ignore: avoid_print
    print('REELBUILDCOST pages_distinct=${keys.length} page_builds=${pageLines.length} '
        'worst_page=$worst keys=${keys.toList()..sort()} total_rebuilds=${log.length}');
    expect(keys.length, lessThanOrEqualTo(6),
        reason: 'three swipes must not build more than the pages touched plus the one preloaded page');
    expect(worst, lessThanOrEqualTo(5),
        reason: 'one page rebuilding more than five times over three swipes is redoing work');
    await t.pumpWidget(const SizedBox());
    for (var i = 0; i < 15; i++) {
      await t.pump(const Duration(seconds: 1));
    }
    t.takeException();
  });
}
