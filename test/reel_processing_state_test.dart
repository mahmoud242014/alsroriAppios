import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';
import 'package:alsrori_app/screens/feed/reels_screen.dart';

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

Map<String, dynamic> reelPost(String id) => {
      'post_id': id,
      'post_type': 'reel',
      'text_plain': 'r$id',
      'post_author_name': 'A',
      'post_author_picture': '',
      'reactions_total_count': 0,
      'comments': '0',
      'i_react': false,
      'reel': {'source': 'https://example.invalid/$id.mp4', 'thumbnail': ''},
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
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('a reel that is still converting says so, then opens itself when it is ready',
      (t) async {
    var ready = false;
    final asked = <String>[];
    debugReelsApi = (endpoint, q) async {
      asked.add('$endpoint ${q ?? {}}');
      if (endpoint == 'feed/posts') {
        /* the listing leaves a converting reel out entirely, which is why the app asks for it */
        return {
          'statusCode': 200,
          'body': {'data': <dynamic>[], 'has_more': false}
        };
      }
      if (endpoint == 'feed/post') {
        return ready
            ? {
                'statusCode': 200,
                'body': {'data': reelPost('9')}
              }
            : {
                'statusCode': 200,
                'body': {
                  'data': {'post_id': '9', 'processing': true}
                }
              };
      }
      return {
        'statusCode': 200,
        'body': {'data': {}}
      };
    };
    addTearDown(() => debugReelsApi = null);

    await t.pumpWidget(ProviderScope(
        child: MaterialApp(home: ReelsScreen(startPostId: '9'))));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));

    /* it says the reel is still processing, in words, and never calls it missing */
    expect(find.textContaining('still processing'), findsOneWidget);
    expect(find.text('This reel is not available'), findsNothing);

    /* the conversion finishes: the next poll picks the reel up with no tap from him */
    ready = true;
    await t.pump(const Duration(seconds: 5));
    await t.pump(const Duration(milliseconds: 400));
    await t.pump(const Duration(milliseconds: 400));

    expect(find.byKey(const ValueKey('reel-9')), findsOneWidget);
    expect(asked.where((a) => a.startsWith('feed/post ')).length, greaterThanOrEqualTo(2));
    t.takeException();
  });
}
