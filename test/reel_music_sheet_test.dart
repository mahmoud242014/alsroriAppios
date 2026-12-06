import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/widgets/music_card.dart';
import 'package:alsrori_app/widgets/reel_music_sheet.dart';

Map post({bool mine = true}) => {
      'post_id': '77',
      'post_type': 'reel',
      'manage_post': mine,
      'post_author_name': 'Mahmoud Ali',
    };

Widget host(Widget child) => MaterialApp(
      localizationsDelegates: const [
        DefaultWidgetsLocalizations.delegate,
        DefaultMaterialLocalizations.delegate,
      ],
      home: Scaffold(body: child),
    );

void main() {
  final sent = <Map<String, dynamic>>[];
  Map? saved;
  var savedCalls = 0;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
  });

  setUp(() {
    sent.clear();
    saved = null;
    savedCalls = 0;
    debugReelMusicSend = (body) async {
      sent.add(Map<String, dynamic>.from(body));
      return {
        'statusCode': 200,
        'body': {
          'data': {
            'music': {
              'id': 12,
              'title': body['title'],
              'artist': body['artist'],
              'audio_url': 'https://cdn.test/a.mp3',
              'cover_url': null,
            }
          }
        }
      };
    };
    debugReelMusicPicker = () async =>
        const PickedMusicAudio(source: 'pending/audio/1', name: 'My Track');
  });

  tearDown(() {
    debugReelMusicSend = null;
    debugReelMusicPicker = null;
    debugReelMusicCoverPicker = null;
  });

  Future<void> open(WidgetTester t, {Map? current, bool mine = true}) async {
    await t.pumpWidget(host(Builder(builder: (c) {
      return Center(
        child: ElevatedButton(
          key: const Key('open'),
          onPressed: () => showModalBottomSheet(
            context: c,
            isScrollControlled: true,
            builder: (_) => ReelMusicSheet(
              post: post(mine: mine),
              current: current,
              onSaved: (m) {
                saved = m;
                savedCalls++;
              },
            ),
          ),
          child: const Text('open'),
        ),
      );
    })));
    await t.tap(find.byKey(const Key('open')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
  }

  testWidgets('a title is required before anything is sent', (t) async {
    await open(t);
    await t.enterText(find.byKey(const ValueKey('reel-music-title')), '   ');
    await t.tap(find.byKey(const ValueKey('reel-music-save')));
    await t.pump();
    expect(sent, isEmpty);
    expect(find.byKey(const ValueKey('reel-music-error')), findsOneWidget);
  });

  testWidgets('audio must be picked before anything is sent', (t) async {
    await open(t);
    await t.enterText(find.byKey(const ValueKey('reel-music-title')), 'Track');
    await t.tap(find.byKey(const ValueKey('reel-music-save')));
    await t.pump();
    expect(sent, isEmpty);
    expect(find.textContaining('Pick an audio file first'), findsOneWidget);
  });

  testWidgets('picking audio fills the title from the file name', (t) async {
    await open(t);
    await t.tap(find.byKey(const ValueKey('reel-music-pick')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    expect(find.text('My Track'), findsWidgets);
    final field = t.widget<TextField>(find.byKey(const ValueKey('reel-music-title')));
    expect(field.controller!.text, 'My Track');
  });

  testWidgets('saving sends the site its own fields and shows the server card', (t) async {
    await open(t);
    await t.tap(find.byKey(const ValueKey('reel-music-pick')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    await t.enterText(find.byKey(const ValueKey('reel-music-artist')), 'Artist');
    await t.tap(find.byKey(const ValueKey('reel-music-save')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(sent, hasLength(1));
    expect(sent.single['post_id'], '77');
    expect(sent.single['source'], 'pending/audio/1');
    expect(sent.single['title'], 'My Track');
    expect(sent.single['artist'], 'Artist');
    expect((sent.single['event_id'] as String).length, greaterThanOrEqualTo(8));
    expect(savedCalls, 1);
    expect(musicLabel(saved!), 'My Track • Artist');
  });

  testWidgets('an empty artist is left out of the request', (t) async {
    await open(t);
    await t.tap(find.byKey(const ValueKey('reel-music-pick')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    await t.tap(find.byKey(const ValueKey('reel-music-save')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(sent.single.containsKey('artist'), isFalse);
  });

  testWidgets('a refusal shows the site message and keeps the reel as it was', (t) async {
    debugReelMusicSend = (body) async => {
          'statusCode': 403,
          'body': {'message': 'This is not your reel'}
        };
    await open(t);
    await t.tap(find.byKey(const ValueKey('reel-music-pick')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    await t.tap(find.byKey(const ValueKey('reel-music-save')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('This is not your reel'), findsOneWidget);
    expect(savedCalls, 0);
    expect(find.byKey(const ValueKey('reel-music-sheet')), findsNothing);
  });

  testWidgets('an unreadable answer is not retried', (t) async {
    var calls = 0;
    debugReelMusicSend = (body) async {
      calls++;
      throw Exception('timeout');
    };
    await open(t);
    await t.tap(find.byKey(const ValueKey('reel-music-pick')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    await t.tap(find.byKey(const ValueKey('reel-music-save')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(calls, 1);
    expect(savedCalls, 0);
    expect(find.textContaining('Music not confirmed'), findsOneWidget);
  });

  testWidgets('removing music confirms first, then sends an empty source', (t) async {
    final current = {
      'id': 12,
      'title': 'Track',
      'artist': 'Artist',
      'audio_url': 'https://cdn.test/a.mp3',
      'cover_url': null,
    };
    debugReelMusicSend = (body) async {
      sent.add(Map<String, dynamic>.from(body));
      return {
        'statusCode': 200,
        'body': {'data': {'music': null}}
      };
    };
    await open(t, current: current);
    expect(find.text('Change music'), findsWidgets);
    await t.tap(find.byKey(const ValueKey('reel-music-remove')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('reel-music-remove-confirm')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('reel-music-remove-confirm')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(sent, hasLength(1));
    expect(sent.single['source'], '');
    expect(sent.single['post_id'], '77');
    expect(savedCalls, 1);
    expect(saved, isNull);
  });

  testWidgets('the sheet prefills the current track', (t) async {
    await open(t, current: {
      'id': 12,
      'title': 'Track',
      'artist': 'Artist',
      'audio_url': 'https://cdn.test/a.mp3',
      'cover_url': null,
    });
    final title = t.widget<TextField>(find.byKey(const ValueKey('reel-music-title')));
    final artist = t.widget<TextField>(find.byKey(const ValueKey('reel-music-artist')));
    expect(title.controller!.text, 'Track');
    expect(artist.controller!.text, 'Artist');
  });
}
