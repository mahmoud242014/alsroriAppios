import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';
import 'package:alsrori_app/screens/feed/reels_screen.dart';

/// A player that initialises at once and never errors.
class FakePlayer extends VideoPlayerPlatform {
  int next = 1;
  final _ctrl = <int, StreamController<VideoEvent>>{};
  @override
  Future<void> init() async {}
  @override
  Future<int?> create(DataSource d) async => _make();
  @override
  Future<int?> createWithOptions(VideoCreationOptions o) async => _make();
  int _make() {
    final id = next++;
    final c = StreamController<VideoEvent>();
    _ctrl[id] = c;
    scheduleMicrotask(() => c.add(VideoEvent(
        eventType: VideoEventType.initialized,
        size: const Size(100, 200),
        duration: const Duration(seconds: 30))));
    return id;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int id) => _ctrl[id]!.stream;
  @override
  Future<void> play(int id) async {}
  @override
  Future<void> pause(int id) async {}
  @override
  Future<void> dispose(int id) async {}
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

Map post() => {
      'post_id': '9',
      'post_type': 'reel',
      'text_plain':
          'A long reel caption that keeps going and going so it needs more than two lines on a phone screen.',
      'post_author_name': 'Mahmoud Ali',
      'post_author_picture': '',
      'user_name': 'mahmoudali',
      'time': DateTime.now()
          .toUtc()
          .subtract(const Duration(days: 3))
          .toString()
          .split('.')
          .first,
      'reactions_total_count': 4,
      'comments': '2',
      'shares': '1',
      'i_react': false,
      'i_save': false,
      'reel': {
        'source': 'https://x.test/r.mp4',
        'thumbnail': 'https://x.test/t.jpg'
      },
    };

void main() {
  late FakePlayer fake;
  setUp(() {
    fake = FakePlayer();
    VideoPlayerPlatform.instance = fake;
    reelInitTimeout = const Duration(milliseconds: 200);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync().path,
    );
  });
  tearDown(() => debugReelMenuRequest = null);

  Future<void> show(WidgetTester t,
      {bool asRoute = false, NavigatorObserver? observer, Map<String, dynamic>? postOverride}) async {
    t.view.physicalSize = const Size(900, 1600);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final page = ReelPage(
        key: UniqueKey(),
        post: postOverride ?? post(),
        active: true,
        visible: true,
        preload: false,
        muted: false,
        onToggleMute: () {});
    await t.pumpWidget(ProviderScope(
        child: MaterialApp(
            navigatorObservers: [if (observer != null) observer],
            home: asRoute
                ? Scaffold(
                    body: Builder(
                        builder: (c) => Center(
                            child: TextButton(
                                key: const Key('open'),
                                onPressed: () => Navigator.of(c).push(
                                    MaterialPageRoute(
                                        builder: (_) => Scaffold(
                                            backgroundColor: Colors.black,
                                            body: page))),
                                child: const Text('open')))))
                : Scaffold(body: page))));
    await t.pump();
    if (asRoute) {
      await t.tap(find.byKey(const Key('open')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
    }
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 120)));
    await t.pump();
  }

  testWidgets(
      'the overlay names the author, the age, the audio and offers menu and close',
      (t) async {
    await show(t);
    expect(find.text('Mahmoud Ali'), findsWidgets);
    expect(find.byKey(const ValueKey('reel_ago')), findsOneWidget);
    expect(find.textContaining('3 days ago'), findsWidgets);
    expect(find.byKey(const ValueKey('reel_music')), findsOneWidget);
    expect(find.textContaining('Original Audio'), findsWidgets);
    expect(find.byKey(const ValueKey('reel_menu')), findsOneWidget);
    expect(find.byKey(const ValueKey('reel_close')), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 2));
  });

  testWidgets('the caption is short with a more line, and opens when tapped',
      (t) async {
    await show(t);
    expect(
        t.widget<Text>(find.byKey(const ValueKey('reel_caption'))).maxLines, 2);
    expect(find.byKey(const ValueKey('reel_caption_more')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('reel_caption_more')));
    await t.pump();
    expect(
        t.widget<Text>(find.byKey(const ValueKey('reel_caption'))).maxLines, 8);
    expect(find.byKey(const ValueKey('reel_caption_more')), findsNothing);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 2));
  });

  testWidgets(
      'the menu saves the reel through the site and only after it answers',
      (t) async {
    final calls = <String>[];
    debugReelMenuRequest = (endpoint, body) async {
      calls.add('$endpoint $body');
      return {
        'statusCode': 200,
        'body': {
          'data': {'i_save': 1}
        }
      };
    };
    await show(t);
    await t.tap(find.byKey(const ValueKey('reel_menu')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('reel-menu-save')));
    await t.pumpAndSettle();
    expect(calls.length, 1);
    expect(calls.first, contains('feed/post/save'));
    expect(calls.first, contains('save: 1'));
    expect(
        find.text(
            'Not confirmed. The site did not answer clearly. Check before trying again.'),
        findsNothing);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 2));
  });

  testWidgets('a save the site does not confirm says so and changes nothing',
      (t) async {
    debugReelMenuRequest = (endpoint, body) async => {
          'statusCode': 200,
          'body': {'data': {}}
        };
    await show(t);
    await t.tap(find.byKey(const ValueKey('reel_menu')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('reel-menu-save')));
    await t.pumpAndSettle();
    expect(
        find.text(
            'Not confirmed. The site did not answer clearly. Check before trying again.'),
        findsWidgets);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 2));
  });

  testWidgets('hide asks the site and only says hidden when it answered hidden',
      (t) async {
    var hidden = false;
    debugReelMenuRequest = (endpoint, body) async {
      if (endpoint == 'feed/post/hide') {
        hidden = true;
        return {
          'statusCode': 200,
          'body': {
            'data': {'hidden': true}
          }
        };
      }
      return {'statusCode': 500, 'body': {}};
    };
    await show(t);
    await t.tap(find.byKey(const ValueKey('reel_menu')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('reel-menu-hide')));
    await t.pumpAndSettle();
    expect(hidden, isTrue);
    expect(find.text('Post hidden'), findsWidgets);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 2));
  });

  testWidgets('the music entry appears only on your own reel', (t) async {
    final mine = Map<String, dynamic>.from(post())..['manage_post'] = true;
    await show(t, postOverride: mine);
    await t.tap(find.byKey(const ValueKey('reel_menu')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const ValueKey('reel-menu-music')), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('someone else\'s reel offers no music entry', (t) async {
    await show(t);
    await t.tap(find.byKey(const ValueKey('reel_menu')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const ValueKey('reel-menu-music')), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a reel that carries a track shows the music card', (t) async {
    final withMusic = Map<String, dynamic>.from(post())
      ..['music'] = {
        'id': 12,
        'title': 'Track',
        'artist': 'Artist',
        'audio_url': 'https://cdn.test/a.mp3',
        'cover_url': null,
      };
    await show(t, postOverride: withMusic);
    expect(find.byKey(const ValueKey('music_card')), findsOneWidget);
    expect(find.text('Track • Artist'), findsOneWidget);
    expect(find.textContaining('Original Audio'), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a reel with no track keeps the author and Original Audio line', (t) async {
    await show(t);
    expect(find.byKey(const ValueKey('music_card')), findsNothing);
    expect(find.textContaining('Original Audio'), findsWidgets);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('the close button pops the player off the stack', (t) async {
    final pops = <Route>[];
    final obs = _PopSpy(pops);
    await show(t, asRoute: true, observer: obs);
    expect(find.byType(ReelPage), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('reel_close')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
    expect(pops.length, 1, reason: 'close pops exactly one route');
  });
}

class _PopSpy extends NavigatorObserver {
  final List<Route> popped;
  _PopSpy(this.popped);
  @override
  void didPop(Route route, Route? previousRoute) => popped.add(route);
}
