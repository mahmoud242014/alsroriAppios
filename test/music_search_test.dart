import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/widgets/music_search.dart';
import 'package:alsrori_app/widgets/music_track.dart';

Map<String, dynamic> _ok(List rows) => {
      'statusCode': 200,
      'body': {'status': 'success', 'data': {'results': rows}}
    };

void main() {
  test('an audio row is read by its own field names', () {
    final p = MusicTrack.read({
      'kind': 'audio',
      'id': 'ov-1',
      'title': 'Midnight Loop',
      'creator': 'Some Artist',
      'duration': '41',
      'license': 'cc0',
      'license_url': 'https://creativecommons.org/publicdomain/zero/1.0/',
      'source': 'openverse',
      'audio_url': 'https://example.com/a.mp3',
      'thumbnail': 'https://example.com/t.jpg',
      'credit_url': 'https://example.com/credit',
    })!;
    expect(p.kind, 'audio');
    expect(p.artist, 'Some Artist');
    expect(p.durationLabel, '0:41');
    expect(p.playable, isTrue);
    expect(p.isLink, isFalse);
    expect(p.label, 'Midnight Loop • Some Artist');
    expect(p.attachProvider, 'openverse');
  });

  test('a link row keeps its pills and is not playable', () {
    final p = MusicTrack.read({
      'kind': 'link',
      'id': 'mb-9',
      'title': 'Some Famous Song',
      'artist': 'Some Famous Artist',
      'cover': 'https://example.com/c.jpg',
      'links': [
        {'name': 'Spotify', 'url': 'https://open.spotify.com/search/x'},
        {'name': 'YouTube', 'url': 'https://youtube.com/results?search_query=x'},
      ],
    })!;
    expect(p.isLink, isTrue);
    expect(p.playable, isFalse);
    expect(p.artist, 'Some Famous Artist');
    expect(p.pills.map((l) => l.label).toList(), ['Spotify', 'YouTube']);
    expect(p.attachProvider, 'musicbrainz');
  });

  test('links that arrive as JSON text are decoded, not stringified', () {
    final p = MusicTrack.read({
      'kind': 'link',
      'id': 'mb-10',
      'title': 'T',
      'artist': 'A',
      'links': '[{"name":"Spotify","url":"https://open.spotify.com/search/y"}]',
    })!;
    expect(p.pills.length, 1);
    expect(p.pills.first.url, 'https://open.spotify.com/search/y');
  });

  test('a search result that can neither play nor point anywhere is dropped', () {
    /* read() keeps a name it can draw; the search list is where a useless row goes away */
    expect(MusicTrack.read({'kind': 'audio', 'id': 'x', 'title': 'T', 'creator': 'A'}), isNotNull);
    expect(MusicTrack.read({'id': 'z'}), isNull);
    final kept = MusicTrack.listFrom({
      'data': {
        'results': [
          {'kind': 'audio', 'id': 'x', 'title': 'Nothing to play', 'creator': 'A'},
          {'kind': 'audio', 'id': 'ok', 'title': 'Real', 'creator': 'A', 'audio_url': 'https://e/a.mp3'},
          {'kind': 'link', 'id': 'l', 'title': 'Pointless', 'artist': 'A', 'links': []},
        ]
      }
    });
    expect(kept.map((t) => t.id).toList(), ['ok']);
  });

  testWidgets('the sheet waits for the last keystroke, lists both kinds, returns the pick', (t) async {
    final queries = <String>[];
    musicApi = (endpoint, {method = 'GET', body, query}) async {
      expect(endpoint, 'feed/music/search');
      queries.add('${query!['q']}');
      return _ok([
        {
          'kind': 'audio',
          'id': 'a1',
          'title': 'Track One',
          'creator': 'Creator',
          'duration': '30',
          'license': 'cc0',
          'source': 'openverse',
          'audio_url': 'https://example.com/a.mp3',
        },
        {
          'kind': 'link',
          'id': 'l1',
          'title': 'Track Two',
          'artist': 'Artist',
          'links': [
            {'name': 'Spotify', 'url': 'https://open.spotify.com/search/z'}
          ],
        },
      ]);
    };
    MusicTrack? picked;
    await t.pumpWidget(MaterialApp(
      home: Builder(
          builder: (c) => TextButton(
              onPressed: () async => picked = await showModalBottomSheet<MusicTrack>(
                  context: c, isScrollControlled: true, builder: (_) => const MusicSearchSheet()),
              child: const Text('open'))),
    ));
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('music_search_field')), 'lo');
    await t.pump(const Duration(milliseconds: 100));
    await t.enterText(find.byKey(const Key('music_search_field')), 'lofi');
    await t.pump(const Duration(milliseconds: 500));
    await t.pumpAndSettle();
    expect(queries, ['lofi'], reason: 'one call, for the last word only');
    expect(find.byKey(const Key('music_row_a1')), findsOneWidget);
    expect(find.byKey(const Key('music_row_l1')), findsOneWidget);
    expect(find.text('Track Two • Artist'), findsNothing);
    expect(find.textContaining('Artist'), findsWidgets);

    await t.tap(find.byKey(const Key('music_row_l1')));
    await t.pumpAndSettle();
    expect(picked, isNotNull);
    expect(picked!.isLink, isTrue);
    expect(picked!.pills.single.label, 'Spotify');
  });

  testWidgets('an empty answer says so in Arabic, and one word is one search', (t) async {
    var calls = 0;
    musicApi = (endpoint, {method = 'GET', body, query}) async {
      calls++;
      return _ok(const []);
    };
    await t.pumpWidget(const MaterialApp(
        home: Scaffold(body: MusicSearchSheet())));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('music_empty')), findsNothing);
    await t.enterText(find.byKey(const Key('music_search_field')), 'zzzz');
    await t.pump(const Duration(milliseconds: 500));
    await t.pumpAndSettle();
    expect(calls, 1);
    expect(find.byKey(const Key('music_empty')), findsOneWidget);
    expect(find.text('No results, try another word'), findsOneWidget);
  });

  test('the attach call sends the provider, the ref and one stable event id', () async {
    Map<String, dynamic>? sent;
    String? path;
    musicApi = (endpoint, {method = 'GET', body, query}) async {
      path = endpoint;
      sent = body;
      return {'statusCode': 200, 'body': {'status': 'success', 'data': {'ok': 1}}};
    };
    final id = musicEventId();
    final r = await attachMusic(postId: '77', provider: 'openverse', ref: 'ov-1', eventId: id);
    expect(path, 'feed/music/attach');
    expect(sent!['post_id'], '77');
    expect(sent!['provider'], 'openverse');
    expect(sent!['ref'], 'ov-1');
    expect(sent!['event_id'], id);
    expect(musicAttachOk(r), isTrue);
    expect(musicAttachOk({'statusCode': 500, 'body': {}}), isFalse);
    expect(musicEventId() == musicEventId(), isFalse, reason: 'a new pick must be a new key');
  });
}
