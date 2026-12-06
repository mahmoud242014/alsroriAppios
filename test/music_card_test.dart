import 'package:easy_localization/easy_localization.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_image_mock/network_image_mock.dart';

import 'package:alsrori_app/widgets/music_card.dart';
import 'package:alsrori_app/widgets/story_chrome.dart';

/// The site sends the same music object on stories and on reels, and the key is
/// null when there is no track:
///   "music": {"id": 12, "title": "Track", "artist": "Artist",
///             "audio_url": "https://...", "cover_url": "https://..." | null}
Map track({String? title = 'Track', String? artist = 'Artist', String? audio = 'https://cdn.test/a.mp3', String? cover}) =>
    {'id': 12, 'title': title, 'artist': artist, 'audio_url': audio, 'cover_url': cover};

Widget host(Widget child) => MaterialApp(
      localizationsDelegates: const [DefaultWidgetsLocalizations.delegate, DefaultMaterialLocalizations.delegate],
      home: Scaffold(body: Center(child: child)),
    );

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
  });

  tearDown(() {
    MusicCard.debugPlay = null;
    MusicCard.debugStop = null;
  });

  group('reading the music object', () {
    test('null, a missing key and an empty object all mean no music', () {
      expect(musicOf(null), isNull);
      expect(musicOf({'post_id': 1}), isNull);
      expect(musicOf({'music': null}), isNull);
      expect(musicOf({'music': {}}), isNull);
      expect(musicOf({'music': {'title': '  ', 'artist': ''}}), isNull);
    });

    test('a real track comes back as a map', () {
      expect(musicOf({'music': track()}), isNotNull);
      expect(musicOf({'music': track(cover: 'https://cdn.test/c.jpg')}), isNotNull);
    });

    test('the label uses what the server sent and invents nothing', () {
      expect(musicLabel(track()), 'Track • Artist');
      expect(musicLabel(track(artist: '')), 'Track');
      expect(musicLabel(track(title: '')), 'Artist');
      expect(musicLabel(track(title: '', artist: '')), '');
    });

    test('the fields read the server keys only', () {
      final m = track(cover: 'https://cdn.test/c.jpg') as Map;
      expect(musicTitleOf(m), 'Track');
      expect(musicArtistOf(m), 'Artist');
      expect(musicAudioUrlOf(m), 'https://cdn.test/a.mp3');
      expect(musicCoverUrlOf(m), 'https://cdn.test/c.jpg');
      expect(musicCoverUrlOf(track() as Map), '');
    });
  });

  group('the card', () {
    testWidgets('draws the note icon and the track line when there is no cover', (t) async {
      await t.pumpWidget(host(MusicCard(music: track() as Map)));
      expect(find.byKey(const ValueKey('music_card')), findsOneWidget);
      expect(find.byKey(const ValueKey('music_card_note')), findsOneWidget);
      expect(find.byKey(const ValueKey('music_card_cover')), findsNothing);
      expect(find.text('Track • Artist'), findsOneWidget);
    });

    testWidgets('draws the track cover when the server sent one', (t) async {
      await mockNetworkImagesFor(() async {
        await t.pumpWidget(host(MusicCard(music: track(cover: 'https://cdn.test/c.jpg') as Map)));
        expect(find.byKey(const ValueKey('music_card_cover')), findsOneWidget);
        expect(find.byKey(const ValueKey('music_card_note')), findsNothing);
        expect(find.text('Track • Artist'), findsOneWidget);
      });
    });

    testWidgets('a tap plays the track url, a second tap stops it', (t) async {
      final played = <String>[];
      var stops = 0;
      MusicCard.debugPlay = (u) async => played.add(u);
      MusicCard.debugStop = () async => stops++;
      await t.pumpWidget(host(MusicCard(music: track() as Map)));
      await t.tap(find.byKey(const ValueKey('music_card')));
      await t.pump();
      expect(played, ['https://cdn.test/a.mp3']);
      await t.tap(find.byKey(const ValueKey('music_card')));
      await t.pump();
      expect(stops, 1);
    });

    testWidgets('a track with no audio url is not tappable', (t) async {
      var plays = 0;
      MusicCard.debugPlay = (_) async => plays++;
      await t.pumpWidget(host(MusicCard(music: track(audio: '') as Map)));
      await t.tap(find.byKey(const ValueKey('music_card')));
      await t.pump();
      expect(plays, 0);
      expect(find.text('Track • Artist'), findsOneWidget);
    });
  });

  group('the story header', () {
    testWidgets('shows the card when the story carries music', (t) async {
      await t.pumpWidget(host(StoryHeader(
        avatarUrl: '',
        name: 'Mahmoud Ali',
        timeLabel: '3d',
        music: track() as Map,
        musicTitle: 'Old Title',
        musicArtist: 'Old Artist',
      )));
      expect(find.byKey(const Key('story_music')), findsOneWidget);
      expect(find.byKey(const ValueKey('music_card')), findsOneWidget);
      expect(find.text('Track • Artist'), findsOneWidget);
      expect(find.textContaining('Old Title'), findsNothing);
    });

    testWidgets('keeps its old line when the story has no music', (t) async {
      await t.pumpWidget(host(const StoryHeader(
        avatarUrl: '',
        name: 'Mahmoud Ali',
        timeLabel: '3d',
        musicTitle: 'Original audio',
      )));
      expect(find.byKey(const Key('story_music')), findsOneWidget);
      expect(find.byKey(const ValueKey('music_card')), findsNothing);
      expect(find.text('Original audio'), findsOneWidget);
    });

    testWidgets('draws no music line at all when there is neither', (t) async {
      await t.pumpWidget(host(const StoryHeader(avatarUrl: '', name: 'Mahmoud Ali', timeLabel: '3d')));
      expect(find.byKey(const Key('story_music')), findsNothing);
      expect(find.byKey(const ValueKey('music_card')), findsNothing);
    });
  });
}
