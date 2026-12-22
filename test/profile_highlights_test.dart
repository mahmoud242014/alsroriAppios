import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/src/localization.dart' show Localization;
import 'package:easy_localization/src/translations.dart' show Translations;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/story_highlights.dart';
import 'package:network_image_mock/network_image_mock.dart';

import 'package:alsrori_app/widgets/profile_highlights.dart';

/// The highlights row: the site's highlights as covers, the New highlight card on your own profile,
/// and nothing at all on a profile that has none.
void _load(Locale locale, String file) {
  final map = jsonDecode(File('assets/translations/$file').readAsStringSync()) as Map<String, dynamic>;
  Localization.load(locale, translations: Translations(map));
}

Widget _app(Widget child) => MaterialApp(home: Scaffold(body: child));

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    _load(const Locale('en', 'US'), 'en-US.json');
  });

  Map<String, dynamic> ok(dynamic data) => {'statusCode': 200, 'body': {'status': 'success', 'data': data}};

  testWidgets('my own profile with no highlights still offers the New highlight card', (t) async {
    await mockNetworkImagesFor(() async {
      storyHighlightsApi = (path, {String method = 'GET', Map<String, dynamic>? body, Map<String, String>? query}) async => ok([]);
      await t.pumpWidget(_app(const ProfileHighlights(userId: 'me', isMe: true)));
      for (var i = 0; i < 20 && find.byKey(const Key('profile_highlights')).evaluate().isEmpty; i++) {
        await t.pump(const Duration(milliseconds: 50));
      }
      expect(find.byKey(const Key('profile_highlights')), findsOneWidget);
      expect(find.byKey(const Key('highlight_new')), findsOneWidget);
      expect(find.text('New highlight'), findsOneWidget);
      await t.tap(find.byKey(const Key('highlight_new')));
      await t.pump();
      expect(find.text('Creating a highlight is not available yet'), findsOneWidget,
          reason: 'no signed answer for the create route yet, so it says so plainly');
    });
  });

  testWidgets('someone else with no highlights shows no row at all', (t) async {
    await mockNetworkImagesFor(() async {
      storyHighlightsApi = (path, {String method = 'GET', Map<String, dynamic>? body, Map<String, String>? query}) async => ok([]);
      await t.pumpWidget(_app(const ProfileHighlights(userId: '7')));
      for (var i = 0; i < 20; i++) {
        await t.pump(const Duration(milliseconds: 50));
      }
      expect(find.byKey(const Key('profile_highlights')), findsNothing);
    });
  });

  testWidgets('highlights render with their titles and counts and open on tap', (t) async {
    await mockNetworkImagesFor(() async {
      StoryHighlight? opened;
      /* the route's own shape, from a real answer: the media ids carry the prefix that says where
         the media came from, and a story that has aged out comes back with an empty time */
      storyHighlightsApi = (path, {String method = 'GET', Map<String, dynamic>? body, Map<String, String>? query}) async => ok([
            {
              'highlight_id': 4,
              'user_id': 7,
              'title': 'Trip',
              'count': 3,
              'cover': 'https://example.com/c.jpg',
              'cover_media_id': null,
              'time': '2026-12-14 06:28:47',
              'stories': [
                {'media_id': 's:62', 'story_id': 30, 'source': 'a.webp', 'is_photo': 1, 'text': '', 'time': '', 'kind': 'story', 'thumb': null, 'expired': 0},
                {'media_id': 's:63', 'story_id': 31, 'source': 'b.jpg', 'is_photo': 1, 'text': '', 'time': '', 'kind': 'story', 'thumb': null, 'expired': 0},
                {'media_id': 'p:64', 'story_id': 0, 'source': 'c.jpg', 'is_photo': 1, 'text': '', 'time': '', 'kind': 'photo', 'thumb': null, 'expired': 0},
              ],
            },
            {'highlight_id': 5, 'title': 'Food', 'count': 1, 'stories': [
              {'media_id': 'v:70', 'story_id': 0, 'source': 'd.mp4', 'is_photo': 0, 'text': '', 'time': '', 'kind': 'video', 'thumb': null, 'expired': 0},
            ]},
          ]);
      await t.pumpWidget(_app(ProfileHighlights(userId: '7', onOpen: (h) => opened = h)));
      for (var i = 0; i < 20 && find.byKey(const Key('highlight_4')).evaluate().isEmpty; i++) {
        await t.pump(const Duration(milliseconds: 50));
      }
      expect(find.text('Trip'), findsOneWidget);
      expect(find.text('3'), findsOneWidget);
      /* three stories inside, one of them a p: photo and one a plain s: story: none of them may be
         dropped, which is what the prefix used to do */
      final parsed = await StoryHighlightsClient().forUser('7');
      final trip = parsed.firstWhere((h) => h.id == 4);
      expect(trip.stories.map((s) => s.mediaId).toList(), [62, 63, 64]);
      expect(trip.count, 3);
      expect(find.text('Food'), findsOneWidget);
      expect(find.byKey(const Key('highlight_new')), findsNothing, reason: 'not my profile');
      await t.tap(find.byKey(const Key('highlight_4')));
      expect(opened?.id, 4);
    });
  });

  test('highlight 8 from the database keeps both of its stories', () async {
    /* the answer Main read off the server for highlight 8, verbatim: two stories, ids with the s:
       prefix, empty times, expired 0, no cover media id */
    storyHighlightsApi = (path, {String method = 'GET', Map<String, dynamic>? body, Map<String, String>? query}) async => {
          'statusCode': 200,
          'body': {
            'status': 'success',
            'data': [
              {
                'highlight_id': 8,
                'user_id': 163,
                'title': 'أبرز اختبار',
                'count': 2,
                'cover': 'https://example.com/alrhl.jpg',
                'cover_media_id': null,
                'time': '2026-12-14 06:28:47',
                'stories': [
                  {'media_id': 's:62', 'story_id': 30, 'source': 'a.webp', 'is_photo': 1, 'text': '', 'time': '', 'kind': 'story', 'thumb': null, 'expired': 0},
                  {'media_id': 's:63', 'story_id': 31, 'source': 'b.jpg', 'is_photo': 1, 'text': '', 'time': '', 'kind': 'story', 'thumb': null, 'expired': 0},
                ],
              }
            ],
          },
        };
    final parsed = await StoryHighlightsClient().forUser('163');
    expect(parsed, hasLength(1));
    expect(parsed.first.id, 8);
    expect(parsed.first.stories.map((s) => s.mediaId).toList(), [62, 63]);
    expect(parsed.first.count, 2);
    /* and it reaches the strip: a highlight with stories behind it is not thrown away */
    expect(visibleHighlights(parsed), hasLength(1));
  });

  testWidgets('an unreadable answer reads as no highlights, not as an error', (t) async {
    await mockNetworkImagesFor(() async {
      storyHighlightsApi = (path, {String method = 'GET', Map<String, dynamic>? body, Map<String, String>? query}) async =>
          {'statusCode': 500, 'body': null};
      await t.pumpWidget(_app(const ProfileHighlights(userId: '7')));
      for (var i = 0; i < 20; i++) {
        await t.pump(const Duration(milliseconds: 50));
      }
      expect(find.byKey(const Key('profile_highlights')), findsNothing);
    });
  });

  testWidgets('the create action is used when a caller supplies one', (t) async {
    await mockNetworkImagesFor(() async {
      var created = 0;
      storyHighlightsApi = (path, {String method = 'GET', Map<String, dynamic>? body, Map<String, String>? query}) async => ok([]);
      await t.pumpWidget(_app(ProfileHighlights(userId: 'me', isMe: true, onNewHighlight: () => created++)));
      for (var i = 0; i < 20 && find.byKey(const Key('highlight_new')).evaluate().isEmpty; i++) {
        await t.pump(const Duration(milliseconds: 50));
      }
      await t.tap(find.byKey(const Key('highlight_new')));
      expect(created, 1);
      expect(find.text('Creating a highlight is not available yet'), findsNothing);
    });
  });

  test('a highlight with nothing in it never reaches the strip', () {
    const zeroCount = StoryHighlight(id: 6, title: 'فارغة');
    const withItems = StoryHighlight(id: 5, title: 'سفر', count: 2);
    const withStories = StoryHighlight(
        id: 7,
        title: 'يوم',
        stories: [HighlightStory(mediaId: 1, storyId: 2, source: '', isPhoto: true)]);
    final kept = visibleHighlights(const [zeroCount, withItems, withStories]);
    expect(kept.map((h) => h.id), [7],
        reason: 'only a highlight with items draws: a count with nothing behind it is the tile that lies');
  });
}
