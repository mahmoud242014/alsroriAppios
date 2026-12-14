import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/src/localization.dart' show Localization;
import 'package:easy_localization/src/translations.dart' show Translations;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/story_highlights.dart';
import 'package:network_image_mock/network_image_mock.dart';

import 'package:alsrori_app/utilities/story_highlights.dart';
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
      storyHighlightsApi = (path, {String method = 'GET', Map<String, dynamic>? body, Map<String, String>? query}) async => ok([
            {'highlight_id': 4, 'title': 'Trip', 'count': 3, 'cover': 'https://example.com/c.jpg'},
            {'highlight_id': 5, 'title': 'Food', 'count': 1},
          ]);
      await t.pumpWidget(_app(ProfileHighlights(userId: '7', onOpen: (h) => opened = h)));
      for (var i = 0; i < 20 && find.byKey(const Key('highlight_4')).evaluate().isEmpty; i++) {
        await t.pump(const Duration(milliseconds: 50));
      }
      expect(find.text('Trip'), findsOneWidget);
      expect(find.text('3'), findsOneWidget);
      expect(find.text('Food'), findsOneWidget);
      expect(find.byKey(const Key('highlight_new')), findsNothing, reason: 'not my profile');
      await t.tap(find.byKey(const Key('highlight_4')));
      expect(opened?.id, 4);
    });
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
}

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
