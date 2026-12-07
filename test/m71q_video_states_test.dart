import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_image_mock/network_image_mock.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';
import 'package:alsrori_app/providers/system_provider.dart';
import 'package:alsrori_app/screens/feed/money_gifts.dart' show moneyStatusFetcher;
import 'package:alsrori_app/screens/feed/story_viewer_screen.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:shared_preferences/shared_preferences.dart';

/* Video states for stories, sponsored stories and reels, with fixtures only: no network, no live
   site, no ad click and no billing. The player is a scripted platform whose frame size the test
   chooses, so portrait and landscape creatives can both be exercised. */

class _FakePlayer extends VideoPlayerPlatform {
  _FakePlayer({this.size = const Size(90, 160), this.holdInit = false, this.failCreate = false});
  final Size size;
  final bool holdInit; // never announces a frame: the first-load state
  final bool failCreate; // the platform refuses the source: the fallback state
  int next = 1;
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
    if (failCreate) throw PlatformException(code: 'VideoError', message: 'unplayable');
    final id = next++;
    urls[id] = uri;
    final c = StreamController<VideoEvent>();
    _ctrl[id] = c;
    if (!holdInit) {
      scheduleMicrotask(() => c.add(VideoEvent(
          eventType: VideoEventType.initialized, size: size, duration: const Duration(seconds: 10))));
    }
    return id;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => _ctrl[playerId]!.stream;
  @override
  Future<void> play(int playerId) async {}
  @override
  Future<void> pause(int playerId) async {}
  @override
  Future<void> setVolume(int playerId, double volume) async {}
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
  Widget buildView(int playerId) => const SizedBox.expand();
  @override
  Widget buildViewWithOptions(VideoViewOptions options) => const SizedBox.expand();
}

Map realStory({String type = 'video'}) => {
      'id': 3,
      'story_id': 3,
      'name': 'A',
      'photo': 'https://example.com/avatar.jpg',
      'is_me': false,
      'items': [
        {'type': type, 'src': 'https://example.com/story.mp4', 'media_id': 5},
      ],
    };

Map adStory({String type = 'video'}) => {
      'id': 'ad_11',
      'is_ad': true,
      'is_ads': true,
      'campaign_id': '11',
      'story_id': 11,
      'ad_title': 'عرض المتجر',
      'ad_description': 'خصم هذا الأسبوع',
      'name': 'متجر',
      'is_me': false,
      'items': [
        {
          'id': 'ad_media_11',
          'is_ad': true,
          'story_id': null,
          'media_id': 0,
          'type': type,
          'src': 'https://example.com/ad.mp4',
        }
      ],
    };

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized();
    await EasyLocalization.ensureInitialized();
    ByteData tj(List<int> b) => ByteData.sublistView(Uint8List.fromList(b));
    await (FontLoader('Tajawal')
          ..addFont(File('assets/fonts/Tajawal/Tajawal-Regular.ttf').readAsBytes().then(tj))
          ..addFont(File('assets/fonts/Tajawal/Tajawal-Bold.ttf').readAsBytes().then(tj)))
        .load();
    final mi =
        '${Platform.environment['HOME']}/alsrori/flutter335/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf';
    await (FontLoader('MaterialIcons')..addFont(File(mi).readAsBytes().then(tj))).load();
  });

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync().path,
    );
  });

  Widget app(Widget child) => ProviderScope(
        overrides: [
          systemProvider.overrideWithValue({
            'chat_photos_enabled': '1',
            'chat_voice_notes_enabled': '1',
            'chat_typing_enabled': '0',
          })
        ],
        child: EasyLocalization(
          supportedLocales: const [Locale('ar', 'SA')],
          path: 'assets/translations',
          fallbackLocale: const Locale('ar', 'SA'),
          startLocale: const Locale('ar', 'SA'),
          child: Builder(
            builder: (context) => MaterialApp(
              locale: context.locale,
              supportedLocales: context.supportedLocales,
              localizationsDelegates: context.localizationDelegates,
              theme: ThemeData(fontFamily: 'Tajawal'),
              home: child,
            ),
          ),
        ),
      );

  Future<void> usePlayer(_FakePlayer p) async {
    VideoPlayerPlatform.instance = p;
  }

  double? videoRatio(WidgetTester t) {
    final boxes = t.widgetList<AspectRatio>(find.byType(AspectRatio));
    for (final b in boxes) {
      if (b.aspectRatio > 0 && b.aspectRatio != 1.0) return b.aspectRatio;
    }
    return null;
  }

  testWidgets('story and sponsored story video states, portrait and landscape, plus first load and '
      'fallback, all from fixtures', (t) async {
    final savedMoney = moneyStatusFetcher;
    moneyStatusFetcher = (p) async => {
          'statusCode': 200,
          'body': {
            'data': {'story_reply_app_enabled': 1}
          }
        };
    addTearDown(() => moneyStatusFetcher = savedMoney);
    t.view.physicalSize = const Size(960, 1700);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);

    await mockNetworkImagesFor(() async {
      /* 1. a real portrait story video: shown at its own ratio inside the portrait frame */
      await usePlayer(_FakePlayer(size: const Size(90, 160)));
      await t.pumpWidget(app(StoryViewerScreen(key: const ValueKey('case1'), initialGroup: 0, groups: [realStory()])));
      await settle(t);
      expect(find.byKey(const Key('story_header')), findsOneWidget);
      expect(find.byType(AspectRatio), findsWidgets);
      expect(videoRatio(t), closeTo(90 / 160, 0.01), reason: 'portrait video at its own ratio');
      expect(find.byKey(const Key('ad_story_bar')), findsNothing);

      /* 2. a real landscape story video: still its own ratio, never stretched or cropped */
      await usePlayer(_FakePlayer(size: const Size(160, 90)));
      await t.pumpWidget(app(StoryViewerScreen(key: const ValueKey('case2'), initialGroup: 0, groups: [realStory()])));
      await settle(t);
      expect(videoRatio(t), closeTo(160 / 90, 0.01), reason: 'landscape video at its own ratio');
      expect(find.byKey(const Key('story_header')), findsOneWidget);
      expect(find.byKey(const Key('ad_story_landscape')), findsNothing,
          reason: 'the ad card treatment is for ads only');

      /* 3. a sponsored portrait creative: the ad bar, none of the story chrome */
      await usePlayer(_FakePlayer(size: const Size(90, 160)));
      await t.pumpWidget(app(StoryViewerScreen(key: const ValueKey('case3'), initialGroup: 0, groups: [adStory()])));
      await settle(t);
      expect(find.byKey(const Key('ad_story_bar')), findsOneWidget);
      expect(find.byKey(const Key('story_header')), findsNothing);
      expect(videoRatio(t), closeTo(90 / 160, 0.01));

      /* 4. a sponsored landscape creative: its own card with the bar attached, not a letterbox
            under a bar at the screen edge */
      await usePlayer(_FakePlayer(size: const Size(1920, 1080)));
      await t.pumpWidget(app(StoryViewerScreen(key: const ValueKey('case4'), initialGroup: 0, groups: [adStory()])));
      await settle(t);
      expect(find.byKey(const Key('ad_story_landscape')), findsOneWidget);
      expect(find.byKey(const Key('ad_story_bar')), findsOneWidget);
      expect(videoRatio(t), closeTo(1920 / 1080, 0.01));
      expect(find.byKey(const Key('story_header')), findsNothing);

      /* 5. first load: the ad's own words, never a black frame with a spinner only */
      await usePlayer(_FakePlayer(holdInit: true));
      await t.pumpWidget(app(StoryViewerScreen(key: const ValueKey('case5'), initialGroup: 0, groups: [adStory()])));
      await settle(t);
      expect(find.byKey(const Key('ad_story_loading')), findsOneWidget);
      expect(find.text('عرض المتجر'), findsOneWidget);

      /* 6. a creative that will not play: the fallback panel with the ad's words */
      await usePlayer(_FakePlayer(failCreate: true));
      await t.pumpWidget(app(StoryViewerScreen(key: const ValueKey('case6'), initialGroup: 0, groups: [adStory()])));
      await settle(t);
      expect(find.byKey(const Key('ad_story_fallback')), findsOneWidget);
      expect(find.text('عرض المتجر'), findsOneWidget);
      expect(find.text('خصم هذا الأسبوع'), findsOneWidget);

      await t.pumpWidget(app(const SizedBox()));
      await t.pump(const Duration(seconds: 11));
    });
  });
}

/// Bounded pumps: a story page can hold an endless image spinner, so pumpAndSettle never ends.
Future<void> settle(WidgetTester t) async {
  await t.runAsync(() => Future.delayed(const Duration(milliseconds: 150)));
  for (var i = 0; i < 10; i++) {
    await t.pump(const Duration(milliseconds: 100));
    dynamic ex;
    while ((ex = t.takeException()) != null) {
      final m = ex.toString();
      if (!m.contains('MissingPluginException') &&
          !m.contains('Future<HttpClientRequest>') &&
          !m.contains('VideoError')) {
        throw ex;
      }
    }
  }
}
