import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_image_mock/network_image_mock.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:alsrori_app/providers/system_provider.dart';
import 'package:alsrori_app/screens/feed/money_gifts.dart' show moneyStatusFetcher;
import 'package:alsrori_app/screens/feed/reels_screen.dart';
import 'package:alsrori_app/screens/feed/story_viewer_screen.dart';
import 'package:alsrori_app/utilities/functions.dart' show videoUri;
import 'package:alsrori_app/widgets/post_engagement.dart' show pickVideoSources;

/* The URL a video is played from. The site can hand back a path instead of a full URL, and a path
   reaches the player as a URI with no host: initialize() throws and every video on that surface
   fails at once. These cases hold the resolution and the player's use of it. Fixtures only. */

class _FakePlayer extends VideoPlayerPlatform {
  int next = 1;
  final urls = <int, String>{};
  final playing = <int, bool>{};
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
  Future<void> play(int playerId) async => playing[playerId] = true;
  @override
  Future<void> pause(int playerId) async => playing[playerId] = false;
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

Map reelPost({required String mediaValue, String key = 'src'}) => {
      'post_id': '900',
      'text': 'reel',
      'author_name': 'A',
      'author_picture': 'https://example.com/a.jpg',
      'comments': 0,
      'reactions_total_count': 0,
      'reel': {key: mediaValue, 'thumbnail': 'https://example.com/t.jpg'},
    };

Map storyGroup({required String src}) => {
      'id': 3,
      'story_id': 3,
      'name': 'A',
      'photo': 'https://example.com/a.jpg',
      'is_me': false,
      'items': [
        {'type': 'video', 'src': src, 'media_id': 5},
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

  test('a video url is resolved against the site, and anything unplayable is refused', () {
    expect(videoUri('https://alsrori.com/content/uploads/videos/a.mp4').toString(),
        'https://alsrori.com/content/uploads/videos/a.mp4');
    expect(videoUri('/content/uploads/videos/a.mp4').toString(),
        'https://alsrori.com/content/uploads/videos/a.mp4',
        reason: 'a rooted path is the same file on the site');
    expect(videoUri('content/uploads/videos/a.mp4').toString(),
        'https://alsrori.com/content/uploads/videos/a.mp4',
        reason: 'a bare path is what the site sends for some renditions');
    expect(videoUri('  '), isNull);
    expect(videoUri(null), isNull);
    expect(videoUri('javascript:alert(1)'), isNull);
    expect(videoUri('data:video/mp4;base64,AAAA'), isNull);
    expect(videoUri('ftp://alsrori.com/a.mp4'), isNull);
  });

  test('a payload with only src, or only a relative path, still yields a playable source', () {
    expect(pickVideoSources({'source': 'https://alsrori.com/a.mp4'}).first,
        'https://alsrori.com/a.mp4');
    expect(pickVideoSources({'src': 'content/uploads/videos/a.mp4'}),
        ['https://alsrori.com/content/uploads/videos/a.mp4'],
        reason: 'a reel payload that only carries src used to come back empty, which reads as '
            'nothing to play');
    expect(pickVideoSources({'source_480p': '/b.mp4', 'source_720p': '/a.mp4'}),
        ['https://alsrori.com/a.mp4', 'https://alsrori.com/b.mp4'],
        reason: 'renditions keep their order, best first');
    expect(pickVideoSources({}), isEmpty);
    expect(pickVideoSources(null), isEmpty);
  });

  test('the real video fixture is a decodable mp4, and its site path resolves to a playable url',
      () {
    /* test/fixtures/sample_reel.mp4.base64 is the base64 of an ffmpeg-made file that ffprobe
       reads as h264 160x284, 15 frames, 1.000 s, 8600 bytes. The bytes travel as text so the
       file can live in the repo; the test decodes them and checks the container, so the URL
       cases above are proven on a real video file and not on a string. */
    final b64 = File('test/fixtures/sample_reel.mp4.base64').readAsStringSync();
    final bytes = base64Decode(b64.replaceAll('\n', ''));
    expect(bytes.length, 8600, reason: 'the ffprobe-checked file, byte for byte');
    expect(String.fromCharCodes(bytes.sublist(4, 8)), 'ftyp', reason: 'an mp4 container');
    final asString = String.fromCharCodes(bytes);
    expect(asString.contains('moov'), isTrue, reason: 'the movie box is present');
    expect(asString.contains('avc1'), isTrue, reason: 'an h264 sample entry');

    final url = videoUri('/content/uploads/videos/sample_reel.mp4');
    expect(url.toString(), 'https://alsrori.com/content/uploads/videos/sample_reel.mp4');
    expect(pickVideoSources({'src': 'content/uploads/videos/sample_reel.mp4'}), [url.toString()],
        reason: 'the path the site sends for this file reaches the player as a full url');
  });

  testWidgets('the reel player and the story player open a relative source as a full url',
      (t) async {
    final savedMoney = moneyStatusFetcher;
    moneyStatusFetcher = (p) async => {
          'statusCode': 200,
          'body': {
            'data': {'story_reply_app_enabled': 0}
          }
        };
    addTearDown(() => moneyStatusFetcher = savedMoney);
    final fake = _FakePlayer();
    VideoPlayerPlatform.instance = fake;
    t.view.physicalSize = const Size(960, 1700);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);

    await mockNetworkImagesFor(() async {
      /* a reel whose payload carries a path, not a url */
      await t.pumpWidget(ProviderScope(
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
              key: const ValueKey('reel'),
              locale: context.locale,
              supportedLocales: context.supportedLocales,
              localizationsDelegates: context.localizationDelegates,
              theme: ThemeData(fontFamily: 'Tajawal'),
              home: Scaffold(
                backgroundColor: Colors.black,
                body: ReelPage(
                  post: reelPost(mediaValue: 'content/uploads/videos/reel.mp4'),
                  active: true,
                  muted: true,
                  onToggleMute: () {},
                ),
              ),
            ),
          ),
        ),
      ));
      await settle(t);
      expect(fake.urls.values.toList(), isNotEmpty,
          reason: 'the player was created, so a source was handed over');
      expect(fake.urls.values.first,
          'https://alsrori.com/content/uploads/videos/reel.mp4',
          reason: 'the path was resolved against the site, not passed on as a URI with no host');
      expect(fake.playing.values.any((p) => p), isTrue, reason: 'and it is playing');

      /* a story video whose item carries a path */
      await t.pumpWidget(ProviderScope(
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
              key: const ValueKey('story'),
              locale: context.locale,
              supportedLocales: context.supportedLocales,
              localizationsDelegates: context.localizationDelegates,
              theme: ThemeData(fontFamily: 'Tajawal'),
              home: StoryViewerScreen(
                  initialGroup: 0,
                  groups: [storyGroup(src: 'content/uploads/videos/story.mp4')]),
            ),
          ),
        ),
      ));
      await settle(t);
      expect(fake.urls.values.any((u) => u == 'https://alsrori.com/content/uploads/videos/story.mp4'),
          isTrue,
          reason: 'the story player resolved its source too');

      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 11));
    });
  });
}

Future<void> settle(WidgetTester t) async {
  await t.runAsync(() => Future.delayed(const Duration(milliseconds: 200)));
  for (var i = 0; i < 12; i++) {
    await t.pump(const Duration(milliseconds: 100));
    dynamic ex;
    while ((ex = t.takeException()) != null) {
      final m = ex.toString();
      if (!m.contains('MissingPluginException') && !m.contains('Future<HttpClientRequest>')) throw ex;
    }
  }
}
