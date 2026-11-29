import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';
import 'package:alsrori_app/screens/feed/reels_screen.dart';
import 'package:alsrori_app/widgets/post_engagement.dart';
import 'package:alsrori_app/screens/feed/reactors_sheet.dart';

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
  Size frame = const Size(100, 200); // simulated video frame size (no decoding)
  int _make(String uri) {
    final id = next++;
    urls[id] = uri;
    playing[id] = false;
    final c = StreamController<VideoEvent>();
    _ctrl[id] = c;
    scheduleMicrotask(() => c.add(VideoEvent(
        eventType: VideoEventType.initialized,
        size: frame,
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

  Widget page(int n,
          {bool active = false, bool visible = true, bool preload = false}) =>
      ReelPage(
          key: ValueKey('r$n'),
          post: post(n),
          active: active,
          visible: visible,
          preload: preload,
          muted: false,
          onToggleMute: () {});

  Future<void> show(WidgetTester t, List<Widget> pages) async {
    t.view.physicalSize = const Size(900, 3000);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
        child: MaterialApp(
            home: Scaffold(
                body: Column(
                    children: [for (final p in pages) Expanded(child: p)])))));
    await t.pump();
    await t.pump();
  }

  Future<void> settle(WidgetTester t) async {
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
    await t.pump();
  }

  testWidgets(
      'only the active visible reel plays; next is prepared but paused; others hold no player',
      (t) async {
    await show(t, [page(1, active: true), page(2, preload: true), page(3)]);
    expect(fake.alive, 2, reason: 'current + next only');
    expect(fake.playingNow.length, 1);
    expect(fake.urls[fake.playingNow.single], contains('r1.mp4'));
  });

  testWidgets(
      'swipe to the next reel: it is already loaded and starts without a new init',
      (t) async {
    await show(t, [page(1, active: true), page(2, preload: true), page(3)]);
    final before = fake.next;
    await show(t, [page(1), page(2, active: true), page(3, preload: true)]);
    await t.pump();
    await t.pump();
    expect(fake.urls[fake.playingNow.single], contains('r2.mp4'));
    expect(fake.next - before, 1,
        reason: 'only the new next reel (r3) was created');
    await settle(t);
    expect(fake.alive, 2, reason: 'r1 was freed, r2 and r3 alive');
  });

  testWidgets(
      'screen not visible (other tab / covered route): everything pauses; visible again resumes',
      (t) async {
    await show(t, [page(1, active: true), page(2, preload: true)]);
    expect(fake.playingNow.length, 1);
    await show(t, [
      page(1, active: true, visible: false),
      page(2, preload: true, visible: false)
    ]);
    expect(fake.playingNow, isEmpty);
    await show(t, [page(1, active: true), page(2, preload: true)]);
    expect(fake.playingNow.length, 1);
    expect(fake.urls[fake.playingNow.single], contains('r1.mp4'));
  });

  testWidgets(
      'app to background pauses the playing reel (audio too); resume restarts it only if the user had not paused',
      (t) async {
    await show(t, [page(1, active: true), page(2, preload: true)]);
    expect(fake.playingNow.length, 1);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await t.pump();
    expect(fake.playingNow, isEmpty, reason: 'nothing plays in the background');
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pump();
    expect(fake.playingNow.length, 1, reason: 'only the active reel resumes, not the preloaded next one');
    expect(fake.urls[fake.playingNow.single], contains('r1.mp4'));
    /* hidden screen + background + resume: stays paused */
    await show(t, [page(1, active: true, visible: false), page(2, preload: true, visible: false)]);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pump();
    expect(fake.playingNow, isEmpty, reason: 'resume must not start a reel that is not on show');
  });

  testWidgets('leaving the screen disposes every player', (t) async {
    await show(t, [page(1, active: true), page(2, preload: true)]);
    await t.pumpWidget(const MaterialApp(home: SizedBox()));
    await t.pump();
    await t.pump();
    await settle(t);
    expect(fake.alive, 0);
    expect(fake.playingNow, isEmpty);
  });

  testWidgets(
      'dropped while still loading: the late player is disposed, never plays',
      (t) async {
    await show(t, [page(1, active: true)]);
    await t.pumpWidget(const MaterialApp(home: SizedBox()));
    await t.pump();
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await settle(t);
    expect(fake.alive, 0);
    expect(fake.events.where((e) => e.startsWith('play')).length,
        lessThanOrEqualTo(1));
    expect(fake.playingNow, isEmpty);
  });

  group('reel reactions (simulated network)', () {
    late List<String?> sent;
    Completer<ReactOutcome>? gate;
    bool nextOk = true;
    setUp(() {
      sent = [];
      gate = null;
      nextOk = true;
      reelReactRequest = (id, r) {
        sent.add(r);
        return gate != null ? gate!.future : Future.value(nextOk ? ReactOutcome.ok : ReactOutcome.rejected);
      };
    });

    Finder likeCount(String n) => find.descendant(of: find.byKey(const ValueKey('reel-like')), matching: find.text(n));

    Future<void> holdAndPick(WidgetTester t, String type) async {
      final g = await t.startGesture(t.getCenter(find.byKey(const ValueKey('reel-like'))));
      await t.pump(const Duration(milliseconds: 700));
      await g.moveTo(t.getCenter(find.byKey(Key('reaction_item_$type'))));
      await t.pump(const Duration(milliseconds: 200));
      await g.up();
      await t.pump(const Duration(milliseconds: 300));
    }

    testWidgets('hold the rail Like, slide to Love: Love is sent and shown at once; tap removes it', (t) async {
      await show(t, [page(1, active: true)]);
      await holdAndPick(t, 'love');
      expect(sent, ['love']);
      expect(likeCount('1'), findsOneWidget, reason: 'count already counts the reaction');
      await t.tap(find.byKey(const ValueKey('reel-like')));
      await t.pump();
      await t.pump();
      expect(sent, ['love', null]);
      expect(likeCount('0'), findsOneWidget);
    });

    testWidgets('rapid choices while a request is open: latest wins, the middle one is never sent', (t) async {
      gate = Completer<ReactOutcome>();
      await show(t, [page(1, active: true)]);
      await holdAndPick(t, 'love');
      await holdAndPick(t, 'wow');
      await holdAndPick(t, 'sad');
      expect(sent, ['love'], reason: 'nothing else is sent while the first request is unanswered');
      final first = gate!;
      gate = null;
      first.complete(ReactOutcome.ok);
      await t.pump();
      await t.pump();
      await t.pump();
      expect(sent, ['love', 'sad']);
      expect(likeCount('1'), findsOneWidget, reason: 'no double counting');
    });

    testWidgets('tapping the reaction count opens the reactors list (only when there is a count)', (t) async {
      final asked = <Map>[];
      debugReactorsApi = (e, q) async {
        asked.add({'e': e, ...q});
        return {'statusCode': 200, 'body': {'data': [], 'has_more': false}};
      };
      addTearDown(() => debugReactorsApi = null);
      await show(t, [page(1, active: true)]);
      expect(find.byKey(const Key('reel-reactors-open')), findsNothing, reason: 'count 0: no entry point');
      await holdAndPick(t, 'love');
      await t.tap(find.byKey(const Key('reel-reactors-open')));
      await t.pump();
      await t.pump();
      expect(find.byKey(const Key('reactors_sheet')), findsOneWidget);
      expect(asked.single, {'e': 'feed/post/reactors', 'id': '1', 'type': 'all', 'offset': '0'});
    });

    testWidgets('a failed request puts the previous state back', (t) async {
      nextOk = false;
      await show(t, [page(1, active: true)]);
      await holdAndPick(t, 'haha');
      await t.pump();
      await t.pump();
      expect(sent, ['haha']);
      expect(likeCount('0'), findsOneWidget);
    });

    testWidgets('unknown outcome: choice kept, not resent, real state read back (stored => saved)', (t) async {
      reelReactRequest = (id, r) {
        sent.add(r);
        return Future.value(ReactOutcome.unknown);
      };
      postStateReader = (id) async => {'post_id': id, 'i_react': true, 'i_reaction': 'haha', 'reactions_total_count': 1};
      await show(t, [page(1, active: true)]);
      await holdAndPick(t, 'haha');
      await t.pump();
      await t.pump();
      expect(sent, ['haha']);
      expect(likeCount('1'), findsOneWidget);
      expect(find.text('Reaction saved'), findsOneWidget);
      await t.pump(const Duration(seconds: 6));
      expect(sent, ['haha'], reason: 'never resent by itself');
    });

    testWidgets('unknown outcome, real state shows it was not stored: the server state returns and the user is told', (t) async {
      reelReactRequest = (id, r) {
        sent.add(r);
        return Future.value(ReactOutcome.unknown);
      };
      postStateReader = (id) async => {'post_id': id, 'i_react': false, 'reactions_total_count': 0};
      await show(t, [page(1, active: true)]);
      await holdAndPick(t, 'haha');
      await t.pump();
      await t.pump();
      expect(likeCount('0'), findsOneWidget);
      expect(find.text('Your reaction is not currently shown on the post. It may still be saved.'), findsOneWidget);
    expect(find.byType(SnackBarAction), findsNothing, reason: 'after unknown plus mismatch there is no action that resends the uncertain write');
      expect(sent, ['haha']);
    });

    testWidgets('unknown outcome and the re-read fails: the choice stays shown as unconfirmed, never as saved', (t) async {
      reelReactRequest = (id, r) {
        sent.add(r);
        return Future.value(ReactOutcome.unknown);
      };
      postStateReader = (id) async => throw Exception('down');
      await show(t, [page(1, active: true)]);
      await holdAndPick(t, 'haha');
      await t.pump();
      await t.pump();
      expect(likeCount('1'), findsOneWidget);
      expect(find.text('Reaction not confirmed. Could not check the post.'), findsOneWidget);
      expect(find.text('Reaction saved'), findsNothing);
      expect(sent, ['haha']);
    });

    testWidgets('double tap sends Like once and never removes a reaction', (t) async {
      await show(t, [page(1, active: true)]);
      final target = find.byType(ReelPage);
      await t.tapAt(t.getCenter(target) - const Offset(100, 0));
      await t.pump(const Duration(milliseconds: 50));
      await t.tapAt(t.getCenter(target) - const Offset(100, 0));
      await t.pump(const Duration(milliseconds: 100));
      await t.pump();
      expect(sent, ['like']);
      await t.tapAt(t.getCenter(target) - const Offset(100, 0));
      await t.pump(const Duration(milliseconds: 50));
      await t.tapAt(t.getCenter(target) - const Offset(100, 0));
      await t.pump(const Duration(milliseconds: 100));
      expect(sent, ['like'], reason: 'second double tap does not toggle it off');
      await t.pump(const Duration(seconds: 1));
    });
  });
}
