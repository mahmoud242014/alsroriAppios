import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';
import 'package:alsrori_app/screens/feed/reels_screen.dart';
import 'package:alsrori_app/widgets/post_engagement.dart';
import 'package:alsrori_app/widgets/tab_navigator.dart';
import 'package:alsrori_app/providers/feed_provider.dart';

/// Simulated player: a url containing "bad" errors, one containing "hang" never answers.
class FakePlayer extends VideoPlayerPlatform {
  int next = 1;
  final urls = <int, String>{};
  final disposed = <int>{};
  final playing = <int, bool>{};
  final _ctrl = <int, StreamController<VideoEvent>>{};
  @override
  Future<void> init() async {}
  @override
  Future<int?> create(DataSource d) async => _make(d.uri ?? '');
  @override
  Future<int?> createWithOptions(VideoCreationOptions o) async => _make(o.dataSource.uri ?? '');
  int _make(String uri) {
    final id = next++;
    urls[id] = uri;
    final c = StreamController<VideoEvent>();
    _ctrl[id] = c;
    if (uri.contains('bad')) {
      scheduleMicrotask(() => c.addError(PlatformException(code: 'VideoError', message: 'bad file')));
    } else if (!uri.contains('hang')) {
      scheduleMicrotask(() => c.add(VideoEvent(
          eventType: VideoEventType.initialized, size: const Size(100, 200), duration: const Duration(seconds: 10))));
    }
    return id;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int id) => _ctrl[id]!.stream;
  @override
  Future<void> play(int id) async => playing[id] = true;
  @override
  Future<void> pause(int id) async => playing[id] = false;
  @override
  Future<void> dispose(int id) async => disposed.add(id);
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

Map post(Map reel) => {
      'post_id': '9',
      'post_type': 'reel',
      'text_plain': 'r',
      'post_author_name': 'A',
      'post_author_picture': '',
      'reactions_total_count': 0,
      'comments': '0',
      'i_react': false,
      'reel': reel,
    };

void main() {
  late FakePlayer fake;
  setUp(() {
    fake = FakePlayer();
    VideoPlayerPlatform.instance = fake;
    reelInitTimeout = const Duration(milliseconds: 200);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync().path,
    );
  });

  Future<void> show(WidgetTester t, Map reel) async {
    t.view.physicalSize = const Size(900, 1600);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
        child: MaterialApp(
            home: Scaffold(
                body: ReelPage(
                    key: UniqueKey(),
                    post: post(reel),
                    active: true,
                    visible: true,
                    preload: false,
                    muted: false,
                    onToggleMute: () {})))));
    await t.pump();
  }

  Future<void> wait(WidgetTester t, int ms) async {
    await t.runAsync(() => Future.delayed(Duration(milliseconds: ms)));
    await t.pump();
  }

  test('pickVideoSources lists each distinct rendition in order', () {
    /* a value that is not a full url resolves against the site, so a bare path is still playable */
    expect(pickVideoSources({'source_720p': 'a', 'source_480p': '', 'source': 'b', 'source_240p': 'a'}),
        ['https://alsrori.com/a', 'https://alsrori.com/b']);
    expect(pickVideoSources({}), isEmpty);
    expect(pickVideoSources(null), isEmpty);
  });

  testWidgets('a failing 720p rendition falls through to the next one and plays', (t) async {
    await show(t, {'source_720p': 'https://x.invalid/bad720.mp4', 'source': 'https://x.invalid/ok.mp4'});
    await wait(t, 100);
    await wait(t, 100);
    expect(find.text('Could not play this video'), findsNothing);
    final playingUrls = [for (final e in fake.playing.entries) if (e.value && !fake.disposed.contains(e.key)) fake.urls[e.key]];
    expect(playingUrls, ['https://x.invalid/ok.mp4']);
    expect(fake.disposed, contains(1), reason: 'the failed attempt is released');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 30));
  });

  testWidgets('a rendition that never answers times out and the next one is tried', (t) async {
    await show(t, {'source_480p': 'https://x.invalid/hang.mp4', 'source': 'https://x.invalid/ok.mp4'});
    await t.pump(const Duration(milliseconds: 300)); /* fake time passes the 200 ms limit */
    await wait(t, 100);
    await wait(t, 100);
    final playingUrls = [for (final e in fake.playing.entries) if (e.value && !fake.disposed.contains(e.key)) fake.urls[e.key]];
    expect(playingUrls, ['https://x.invalid/ok.mp4']);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('every rendition failing shows the error with a visible, labelled Retry', (t) async {
    await show(t, {'source_720p': 'https://x.invalid/bad1.mp4', 'source': 'https://x.invalid/bad2.mp4'});
    await wait(t, 100);
    await wait(t, 100);
    expect(find.text('Could not play this video'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    final txt = t.widget<Text>(find.text('Retry'));
    expect(txt.style?.color, Colors.white);
  });

  testWidgets('HidesDock: the floating dock is treated as hidden only while it is mounted', (t) async {
    expect(mediaRouteOnScreen(), false);
    await t.pumpWidget(const MaterialApp(home: HidesDock(child: SizedBox())));
    expect(mediaRouteOnScreen(), true);
    await t.pumpWidget(const MaterialApp(home: SizedBox()));
    await t.pump();
    expect(mediaRouteOnScreen(), false);
  });

  testWidgets('a failed comments read shows an error with Retry, not "No comments yet"', (t) async {
    var n = 0;
    t.view.physicalSize = const Size(900, 1600);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
        overrides: [
          postCommentsProvider.overrideWith((ref, id) async {
            n++;
            if (n == 1) throw Exception('comments 500');
            return <dynamic>[];
          })
        ],
        child: MaterialApp(home: Builder(builder: (c) => TextButton(onPressed: () => showCommentsSheet(c, '5'), child: const Text('open'))))));
    await t.tap(find.text('open'));
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.byKey(const Key('comments_load_error')), findsOneWidget);
    expect(find.text('No comments yet'), findsNothing);
    await t.tap(find.byKey(const Key('comments_retry')));
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(n, 2);
    expect(find.byKey(const Key('comments_load_error')), findsNothing);
  });
}
