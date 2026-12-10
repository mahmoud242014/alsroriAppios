import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/widgets/music_track.dart';

/* The two objects the live site actually stores on a post, verbatim. */
const _audio = {
  'id': 10,
  'provider': 'openverse',
  'kind': 'audio',
  'links': [],
  'ref': '2c51e4eb-dbe7-468c-ba6c-d1c85a1b71ae',
  'title': 'Piano Melody',
  'artist': 'benpm',
  'duration': 10,
  'license': 'by',
  'license_url': 'https://creativecommons.org/licenses/by/4.0/',
  'credit_url': 'https://freesound.org/people/benpm/sounds/186942',
  'audio_url': 'https://cdn.freesound.org/previews/186/186942_2594536-hq.mp3',
  'cover_url': null,
};

const _link = {
  'id': 11,
  'provider': 'musicbrainz',
  'kind': 'link',
  'links': [
    {'label': 'Spotify', 'url': 'https://open.spotify.com/search/Klara%20%26%20Jag%20Tame%20Impala'},
    {'label': 'YouTube', 'url': 'https://www.youtube.com/results?search_query=Klara%20%26%20Jag%20Tame%20Impala'},
  ],
  'ref': 'cc140ba7-f608-4194-a232-dae122385b0f',
  'title': 'Tame Impala',
  'artist': 'Klara &amp;amp;amp; Jag',
  'duration': 184,
  'license': '',
  'license_url': '',
  'credit_url': 'https://musicbrainz.org/recording/cc140ba7-f608-4194-a232-dae122385b0f',
  'audio_url': '',
  'cover_url': 'https://coverartarchive.org/release/deceb8ad-6b63-40c3-8e7e-6762e05030c5/front-250',
};

void main() {
  tearDown(() {
    MusicTrackCard.debugPlay = null;
    MusicTrackCard.debugStop = null;
    MusicTrackCard.debugOpen = null;
  });

  test('the audio object the site stores is playable, with no pills', () {
    final t = MusicTrack.read(_audio)!;
    expect(t.kind, 'audio');
    expect(t.playable, isTrue);
    expect(t.isLink, isFalse);
    expect(t.artist, 'benpm', reason: 'an audio row carries its creator in artist');
    expect(t.durationLabel, '0:10');
    expect(t.pills, isEmpty);
    expect(t.license, 'by');
    expect(t.attachProvider, 'openverse');
    expect(t.attachRef, '2c51e4eb-dbe7-468c-ba6c-d1c85a1b71ae');
  });

  test('the link object keeps its two pills, decodes its name, and never plays', () {
    final t = MusicTrack.read(_link)!;
    expect(t.isLink, isTrue);
    expect(t.playable, isFalse);
    expect(t.pills.map((p) => p.label).toList(), ['Spotify', 'YouTube']);
    expect(t.artist, 'Klara & Jag', reason: 'entities are decoded until they stop changing');
    expect(t.coverUrl, 'https://coverartarchive.org/release/deceb8ad-6b63-40c3-8e7e-6762e05030c5/front-250');
    expect(t.durationLabel, '3:04');
    expect(t.attachProvider, 'musicbrainz');
  });

  test('a story item is read from music_pills, never from music_links', () {
    final t = MusicTrack.ofItem({
      'music_kind': 'link',
      'music_pills': 'Spotify|https://open.spotify.com/search/x;;YouTube|https://www.youtube.com/results?search_query=x',
      'music_links': '[object Object],[object Object]',
      'music_credit_url': 'https://musicbrainz.org/recording/x',
      'audio': '',
      'audio_title': 'Tame Impala',
      'audio_artist': 'Klara',
      'audio_cover': '',
    })!;
    expect(t.kind, 'link');
    expect(t.pills.length, 2);
    expect(t.pills.first.url, 'https://open.spotify.com/search/x');
    expect(t.title, 'Tame Impala');
    expect(t.audioUrl, isEmpty);
  });

  test('a search row is read by its own names', () {
    final a = MusicTrack.read({
      'kind': 'audio', 'id': 'ov1', 'title': 'Loop', 'creator': 'Someone', 'duration': '41',
      'license': 'cc0', 'license_url': 'https://x', 'source': 'openverse',
      'audio_url': 'https://example.com/a.mp3', 'thumbnail': 'https://example.com/t.jpg',
    })!;
    expect(a.artist, 'Someone');
    expect(a.coverUrl, 'https://example.com/t.jpg');
    final l = MusicTrack.read({
      'kind': 'link', 'id': 'mb1', 'title': 'Song', 'artist': 'Artist',
      'links': [{'name': 'Spotify', 'url': 'https://open.spotify.com/search/z'}],
    })!;
    expect(l.pills.single.label, 'Spotify');
  });

  test('an empty or trackless object reads as nothing at all', () {
    expect(MusicTrack.read(null), isNull);
    expect(MusicTrack.read(const {}), isNull);
    expect(MusicTrack.read(const {'kind': 'audio', 'audio_url': ''}), isNull);
  });

  testWidgets('an audio card plays only on a tap, and the pill opens its url', (t) async {
    final played = <String>[];
    final opened = <String>[];
    MusicTrackCard.debugPlay = (u) async => played.add(u);
    MusicTrackCard.debugStop = () async {};
    MusicTrackCard.debugOpen = (_, u) async {
      opened.add(u);
      return true;
    };

    await t.pumpWidget(MaterialApp(
        home: Scaffold(body: MusicTrackCard(track: MusicTrack.read(_audio)!))));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('music_track_title')), findsOneWidget);
    expect(find.text('Piano Melody'), findsOneWidget);
    expect(find.text('benpm'), findsOneWidget);
    expect(played, isEmpty, reason: 'nothing autoplays');

    await t.tap(find.byKey(const ValueKey('music_track_play')));
    await t.pumpAndSettle();
    expect(played, ['https://cdn.freesound.org/previews/186/186942_2594536-hq.mp3']);
    expect(find.byIcon(Icons.pause_circle), findsOneWidget);

    await t.tap(find.byKey(const ValueKey('music_track_credit')));
    await t.pumpAndSettle();
    expect(opened, ['https://freesound.org/people/benpm/sounds/186942'],
        reason: 'the credit line opens the creator, not the licence');
  });

  testWidgets('a link card shows two pills, no player, and opens the tapped url', (t) async {
    final opened = <String>[];
    final played = <String>[];
    MusicTrackCard.debugPlay = (u) async => played.add(u);
    MusicTrackCard.debugOpen = (_, u) async {
      opened.add(u);
      return true;
    };
    final track = MusicTrack.read(Map<String, dynamic>.from(_link)..['cover_url'] = '')!;
    await t.pumpWidget(MaterialApp(home: Scaffold(body: MusicTrackCard(track: track))));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('music_track_play')), findsNothing,
        reason: 'a commercial track has nothing to play here');
    expect(find.byKey(const ValueKey('music_pill_Spotify')), findsOneWidget);
    expect(find.byKey(const ValueKey('music_pill_YouTube')), findsOneWidget);

    await t.tap(find.byKey(const ValueKey('music_pill_Spotify')));
    await t.pumpAndSettle();
    expect(opened.single, 'https://open.spotify.com/search/Klara%20%26%20Jag%20Tame%20Impala');
    expect(played, isEmpty);
  });
}
