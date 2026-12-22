import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';
import 'package:alsrori_app/screens/feed/reels_screen.dart';
import 'package:alsrori_app/screens/main/main_screen.dart';
import 'package:alsrori_app/widgets/root_dock_overlay.dart' show dockRouteSignal;
import 'package:alsrori_app/widgets/tab_navigator.dart';
import 'package:alsrori_app/widgets/ad_card.dart';
import 'package:alsrori_app/widgets/post_engagement.dart'
    show postStateReader, showCommentsSheet;

/// M71-O: the five defects the user's screen recordings showed.
class _FakePlayer extends VideoPlayerPlatform {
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

Map _reel() => {
      'post_id': '9',
      'post_type': 'reel',
      'text_plain': 'reel caption',
      'post_author_name': 'Mahmoud Ali',
      'post_author_picture': '',
      'user_name': 'mahmoudali',
      'time': DateTime.now()
          .toUtc()
          .subtract(const Duration(days: 3))
          .toString()
          .split('.')
          .first,
      'reactions_total_count': 1,
      'comments': '0',
      'shares': '0',
      'i_react': false,
      'reel': {
        'source': 'https://x.test/r.mp4',
        'thumbnail': 'https://x.test/t.jpg'
      },
    };

Map _ad({int postId = 0}) => {
      'campaign_id': '',
      'title': 'Test post verification 1792162958991',
      'advertiser_name': 'Mahmoud Ali',
      'advertiser_user_id': 5,
      'allow_messages': true,
      'cta': 'Learn more',
      'url': 'https://x.test/a',
      'image': '',
      'text': 'M',
      if (postId > 0) 'post_id': postId,
    };

void main() {
  setUp(() {
    VideoPlayerPlatform.instance = _FakePlayer();
    reelInitTimeout = const Duration(milliseconds: 200);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync().path,
    );
  });

  testWidgets('reel player: the screen title never prints over the author name',
      (t) async {
    t.view.physicalSize = const Size(900, 1600);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    debugReelsApi = (endpoint, q) async => {
          'statusCode': 200,
          'body': {
            'data': [_reel()],
            'has_more': false
          }
        };
    addTearDown(() => debugReelsApi = null);
    await t.pumpWidget(
        ProviderScope(child: MaterialApp(home: const ReelsScreen())));
    await t.pump();
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 150)));
    await t.pump();
    /* the reel page is on screen with its own header */
    expect(find.text('Mahmoud Ali'), findsWidgets);
    /* the screen's own "Reels" bar and back arrow stay out of its way */
    expect(find.byKey(const Key('reels_title')), findsNothing);
    expect(find.byKey(const Key('reels_back')), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets(
      'ad card at 360 px: the title keeps its own line, no word is broken in two',
      (t) async {
    t.view.physicalSize = const Size(360, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
        child: MaterialApp(
            home: Scaffold(
                body: SingleChildScrollView(
                    child: AdCard(
                        ad: _ad(),
                        imageBuilder: (u) => const SizedBox(height: 80)))))));
    await t.pump();
    final title = t.widget<Text>(find.text('Test post verification 1792162958991'));
    expect(title.softWrap, isFalse, reason: 'a narrow column must not wrap the title');
    expect(title.maxLines, 1);
    expect(
        t.getSize(find.text('Test post verification 1792162958991')).width,
        greaterThan(150),
        reason: 'the title gets the card width, not the space left by the buttons');
    expect(find.byKey(const Key('ad_cta')), findsOneWidget);
    /* the message button is gone from every ad card: one action, full width */
    expect(find.byKey(const Key('ad_message')), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('ad card: a promoted post that will not load stops the blue bar',
      (t) async {
    final old = postStateReader;
    postStateReader = (id) async => null;
    addTearDown(() => postStateReader = old);
    t.view.physicalSize = const Size(360, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
        child: MaterialApp(
            home: Scaffold(
                body: SingleChildScrollView(
                    child: AdCard(
                        ad: _ad(postId: 7),
                        imageBuilder: (u) => const SizedBox(height: 80)))))));
    await t.pump();
    await t.pump();
    expect(find.byKey(const Key('ad_post_loading')), findsNothing,
        reason: 'an unreadable promoted post leaves the creative, not a spinner');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('photo viewer comment sheet leaves most of the picture visible',
      (t) async {
    t.view.physicalSize = const Size(360, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
        child: MaterialApp(
            home: Builder(
                builder: (c) => Scaffold(
                    body: Center(
                        child: TextButton(
                            key: const Key('open'),
                            onPressed: () => showCommentsSheet(c, '1',
                                initialSize: 0.55),
                            child: const Text('open'))))))));
    await t.tap(find.byKey(const Key('open')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    final h = t.getSize(find.byType(DraggableScrollableSheet)).height;
    expect(h, lessThan(800 * 0.62), reason: 'the sheet no longer takes 70%');
    expect(h, greaterThan(800 * 0.45));
    await t.pumpWidget(const SizedBox());
  });

  testWidgets(
      'dock: a page opened over a full-screen reel and closed again brings the dock back',
      (t) async {
    t.view.physicalSize = const Size(360, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    late BuildContext shell;
    await t.pumpWidget(MaterialApp(
        navigatorObservers: [dockRouteSignal],
        home: Navigator(
            key: homeNavigatorKey,
            onGenerateRoute: (_) => MaterialPageRoute(
                builder: (c) => Scaffold(
                    body: Builder(builder: (c2) {
                  shell = c2;
                  return ShellDockGate(
                      activeIndex: 0,
                      child: FloatingDock(
                          activeIndex: 0,
                          avatarUrl: null,
                          onSelect: (_) {},
                          messagesCounter: '0',
                          notificationsCounter: '0'));
                }))))));
    await t.pumpAndSettle();
    expect(find.byType(FloatingDock), findsOneWidget);
    /* a reel: a media route, so the dock goes away */
    homeNavigatorKey.currentState!
        .push(mediaRoute((_) => const Scaffold(backgroundColor: Colors.black)));
    await t.pumpAndSettle();
    expect(find.byType(FloatingDock), findsNothing);
    /* the ad's link viewer opens over it, then closes */
    Navigator.of(shell, rootNavigator: true)
        .push(MaterialPageRoute(builder: (_) => const Scaffold(body: Text('link'))));
    await t.pumpAndSettle();
    Navigator.of(shell, rootNavigator: true).pop();
    await t.pumpAndSettle();
    expect(find.text('link'), findsNothing);
    expect(find.byType(FloatingDock), findsNothing,
        reason: 'back on the reel: no dock over the full-screen player');
    homeNavigatorKey.currentState!.pop();
    await t.pumpAndSettle();
    expect(find.byType(FloatingDock), findsOneWidget,
        reason: 'leaving the reel brings the dock back');
    homeNavigatorKey.currentState!.pop();
    await t.pumpAndSettle();
    await t.pumpWidget(const SizedBox());
  });
}
