import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_image_mock/network_image_mock.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/providers/feed_provider.dart';
import 'package:alsrori_app/screens/feed/story_viewer_screen.dart';
import 'package:alsrori_app/widgets/music_track.dart';
import 'package:alsrori_app/widgets/story_music.dart';

/// What he asked for at 10:34: the track is a small chip in the story header, tapping it
/// opens a song view, and the audio starts by itself when the story opens, stops when the
/// story closes, pauses when the slide is not the one showing, and never plays over a slide
/// that has its own video sound.
void main() {
  final played = <String>[];
  final stops = <String>[];
  final paused = <String>[];
  final resumed = <String>[];
  final opened = <String>[];

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
  });

  setUp(() {
    played.clear();
    stops.clear();
    paused.clear();
    resumed.clear();
    opened.clear();
    StoryMusicAudio.debugPlay = (url) async => played.add(url);
    StoryMusicAudio.debugStop = () async => stops.add('stop');
    StoryMusicAudio.debugPause = () async => paused.add('pause');
    StoryMusicAudio.debugResume = () async => resumed.add('resume');
    StorySongSheet.debugOpen = (_, url) async {
      opened.add(url);
      return true;
    };
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync().path,
    );
  });

  tearDown(() {
    StoryMusicAudio.debugPlay = null;
    StoryMusicAudio.debugStop = null;
    StoryMusicAudio.debugPause = null;
    StoryMusicAudio.debugResume = null;
    StorySongSheet.debugOpen = null;
  });

  /* CachedNetworkImage (cache_manager) escapes mockNetworkImagesFor entirely: swallow the
     image-resource errors, keep every other error fatal. */
  Future<void> quietly(Future<void> Function() body) async {
    final prev = FlutterError.onError;
    FlutterError.onError = (d) {
      final m = d.exceptionAsString();
      if (!m.contains('HttpClientRequest')) prev?.call(d);
    };
    try {
      await body();
    } finally {
      FlutterError.onError = prev;
    }
  }

  Future<void> open(WidgetTester t, List<Map> items) async {
    await mockNetworkImagesFor(() async {
      await t.pumpWidget(ProviderScope(
        overrides: [storiesAdsProvider.overrideWithValue(const [])],
        child: MaterialApp(
          home: StoryViewerScreen(initialGroup: 0, groups: [
            {'name': 'Me', 'photo': 'https://example.com/a.jpg', 'is_me': false, 'items': items},
          ]),
        ),
      ));
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
    });
  }

  /* the viewer's own 5 s advance timer must not outlive the test */
  Future<void> close(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 6));
    await t.pump();
  }

  testWidgets('a story with a track plays it on its own, from the resolved uploads url', (t) async {
    await quietly(() async {
      await open(t, [
        {
          'type': 'photo',
          'src': 'https://example.com/p.jpg',
          'media_id': 6,
          'audio': 'sounds/2026/12/track.mp3',
          'audio_title': 'Nights',
          'audio_artist': 'Someone',
        },
      ]);
      expect(played, ['https://alsrori.com/content/uploads/sounds/2026/12/track.mp3'],
          reason: 'no tap: the track starts with the story');
      expect(find.byKey(const Key('story_music_chip')), findsOneWidget);
      expect(find.text('Nights'), findsOneWidget);
      await close(t);
    });
  });

  testWidgets('a story with no track plays nothing', (t) async {
    await quietly(() async {
      await open(t, [
        {'type': 'photo', 'src': 'https://example.com/p.jpg', 'media_id': 6},
      ]);
      expect(played, isEmpty);
      expect(find.byKey(const Key('story_music_chip')), findsNothing);
      await close(t);
    });
  });

  testWidgets('a video slide never plays the story track over its own sound', (t) async {
    await quietly(() async {
      await open(t, [
        {
          'type': 'video',
          'src': '',
          'media_id': 6,
          'audio': 'sounds/2026/12/track.mp3',
          'audio_title': 'Nights',
        },
      ]);
      expect(played, isEmpty);
      await close(t);
    });
  });

  testWidgets('the next slide stops the first track and starts its own', (t) async {
    await quietly(() async {
      await open(t, [
        {'type': 'photo', 'src': 'https://example.com/p.jpg', 'media_id': 6, 'audio': 'sounds/a.mp3', 'audio_title': 'A'},
        {'type': 'photo', 'src': 'https://example.com/q.jpg', 'media_id': 7, 'audio': 'sounds/b.mp3', 'audio_title': 'B'},
      ]);
      expect(played, ['https://alsrori.com/content/uploads/sounds/a.mp3']);
      await t.pump(const Duration(seconds: 5));
      await t.pump(const Duration(milliseconds: 50));
      expect(stops, isNotEmpty, reason: 'the slide the viewer left stops its track');
      expect(played.last, 'https://alsrori.com/content/uploads/sounds/b.mp3');
      await close(t);
    });
  });

  testWidgets('closing the story stops the track', (t) async {
    await quietly(() async {
      await open(t, [
        {'type': 'photo', 'src': 'https://example.com/p.jpg', 'media_id': 6, 'audio': 'sounds/a.mp3', 'audio_title': 'A'},
      ]);
      expect(played, hasLength(1));
      expect(stops, isEmpty);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 6));
      expect(stops, isNotEmpty, reason: 'the viewer closed, so the sound stops');
    });
  });

  testWidgets('a track with audio opens the song view, and its pills open in the app', (t) async {
    await quietly(() async {
      await open(t, [
        {
          'type': 'photo',
          'src': 'https://example.com/p.jpg',
          'media_id': 6,
          'music_kind': 'link',
          'audio': 'sounds/tame.mp3',
          'audio_title': 'Tame Impala',
          'audio_artist': 'Klara & Jag',
          'music_pills': 'Spotify|https://open.spotify.com/track/x;;YouTube|https://youtu.be/y',
          'music_license': 'by',
        },
      ]);
      expect(find.text('Tame Impala'), findsOneWidget);
      await t.tap(find.byKey(const Key('story_music_chip')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const Key('story_song_sheet')), findsOneWidget);
      expect(find.byKey(const Key('story_song_title')), findsOneWidget);
      expect(find.text('Klara & Jag'), findsOneWidget);
      expect(find.byKey(const Key('story_song_pill_Spotify')), findsOneWidget);
      expect(find.byKey(const Key('story_song_pill_YouTube')), findsOneWidget);
      await t.tap(find.byKey(const Key('story_song_pill_Spotify')));
      await t.pump();
      expect(opened, ['https://open.spotify.com/track/x']);
      await t.tap(find.byKey(const Key('story_song_close')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const Key('story_song_sheet')), findsNothing);
      await close(t);
    });
  });

  testWidgets('the song view control drives the story player, not a second one', (t) async {
    await quietly(() async {
      await open(t, [
        {
          'type': 'photo',
          'src': 'https://example.com/p.jpg',
          'media_id': 6,
          'audio': 'sounds/a.mp3',
          'audio_title': 'Nights',
          'audio_artist': 'Someone',
        },
      ]);
      expect(played, hasLength(1));
      await t.tap(find.byKey(const Key('story_music_chip')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      await t.tap(find.byKey(const Key('story_song_play')));
      await t.pump();
      expect(paused, hasLength(1), reason: 'the sheet pauses the track the story started');
      expect(played, hasLength(1), reason: 'and never starts a second copy');
      await t.tap(find.byKey(const Key('story_song_play')));
      await t.pump();
      expect(resumed, hasLength(1));
      await t.tap(find.byKey(const Key('story_song_close')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      await close(t);
    });
  });

  testWidgets('a stored position draws the sticker there instead of the header chip', (t) async {
    await quietly(() async {
      t.view.physicalSize = const Size(400, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await open(t, [
        {
          'type': 'photo',
          'src': 'https://example.com/p.jpg',
          'media_id': 6,
          'audio': 'sounds/a.mp3',
          'audio_title': 'Nights',
          'music_pos': {'x': 0.25, 'y': 0.5},
        },
      ]);
      expect(find.byKey(const Key('story_music_sticker')), findsOneWidget);
      expect(find.byKey(const Key('story_music_chip')), findsNothing,
          reason: 'the site stored a position, so the chip is not drawn as well');
      final at = t.getTopLeft(find.byKey(const Key('story_music_sticker')));
      expect(at.dx, closeTo(0.25 * 400 - 85, 1.5), reason: 'the sticker is centred on the stored x');
      expect(at.dy, closeTo(0.5 * 800 - 19, 1.5), reason: 'and on the stored y');
      expect(played, hasLength(1), reason: 'it still plays on its own');
      await close(t);
    });
  });

  testWidgets('a story with no stored position keeps the header chip', (t) async {
    await quietly(() async {
      await open(t, [
        {'type': 'photo', 'src': 'https://example.com/p.jpg', 'media_id': 6, 'audio': 'sounds/a.mp3', 'audio_title': 'Nights'},
      ]);
      expect(find.byKey(const Key('story_music_chip')), findsOneWidget);
      expect(find.byKey(const Key('story_music_sticker')), findsNothing);
      await close(t);
    });
  });

  testWidgets('a link-only track opens the provider instead of a play control', (t) async {
    await quietly(() async {
      await open(t, [
        {
          'type': 'photo',
          'src': 'https://example.com/p.jpg',
          'media_id': 6,
          'music_kind': 'link',
          'audio_title': 'Tame Impala',
          'music_pills': 'Spotify|https://open.spotify.com/track/x;;YouTube|https://youtu.be/y',
        },
      ]);
      /* the mark says it points somewhere rather than that it plays */
      final mark = t.widget<Icon>(find.byKey(const Key('story_music_mark')));
      expect(mark.icon, Icons.open_in_new);
      await t.tap(find.byKey(const Key('story_music_chip')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(opened, ['https://open.spotify.com/track/x'], reason: 'the provider itself, not the song view');
      expect(find.byKey(const Key('story_song_sheet')), findsNothing);
      await close(t);
    });
  });

  test('music_pos is read as a map, as JSON text or as a pair, and never guessed', () {
    expect(MusicTrack.parsePos({'x': 0.25, 'y': 0.5}), (0.25, 0.5));
    expect(MusicTrack.parsePos('{"x":"0.1","y":"0.9"}'), (0.1, 0.9));
    expect(MusicTrack.parsePos([0.3, 0.7]), (0.3, 0.7));
    expect(MusicTrack.parsePos(null), isNull);
    expect(MusicTrack.parsePos({'x': 1.4, 'y': 0.5}), isNull, reason: 'outside the frame is no position');
    expect(MusicTrack.parsePos('not json'), isNull);
    expect(MusicTrack.ofItem({'audio': 'a.mp3', 'music_pos': {'x': 0.2, 'y': 0.8}})!.posX, 0.2);
  });

  test('a story path becomes a playable url, and a full url is left alone', () {
    final path = MusicTrack.ofItem({'audio': 'sounds/x.mp3', 'audio_title': 'T'})!;
    expect(path.audioUrl, 'https://alsrori.com/content/uploads/sounds/x.mp3');
    final full = MusicTrack.ofItem({'audio': 'https://cdn.test/a.mp3'})!;
    expect(full.audioUrl, 'https://cdn.test/a.mp3');
  });
}
