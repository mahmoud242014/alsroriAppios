import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_image_mock/network_image_mock.dart';

import 'package:alsrori_app/screens/feed/feed_screen.dart';
import 'package:alsrori_app/screens/feed/story_viewer_screen.dart';

final fakePost = {
  'post_id': '19',
  'post_type': 'photos',
  'privacy': 'public',
  'time': DateTime.now().toUtc().subtract(const Duration(hours: 3)).toString().split('.').first,
  'text_plain': 'أهلاً بالجميع في الصروري',
  'post_author_name': 'Mahmoud Ali',
  'post_author_picture': 'https://example.com/avatar.jpg',
  'post_author_verified': '1',
  'reactions_total_count': 12,
  'comments': '4',
  'shares': '1',
  'photos': [
    {'source': 'https://example.com/p1.jpg'},
    {'source': 'https://example.com/p2.jpg'},
  ],
};

final fakeGroups = [
  {
    'id': 'user_1',
    'photo': 'https://example.com/avatar.jpg',
    'name': 'Mahmoud Ali',
    'is_me': true,
    'seen': false,
    'items': [
      {'id': 'media_1', 'type': 'photo', 'src': 'https://example.com/s1.jpg', 'linkText': 'test caption'},
      {'id': 'media_2', 'type': 'photo', 'src': 'https://example.com/s2.jpg', 'linkText': '', 'audio': 'https://example.com/a.mp3', 'audio_title': 'Track', 'audio_artist': 'Artist'},
    ],
  },
];

void main() {
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync().path,
    );
  });

  testWidgets('PostCard renders like the feed design', (tester) async {
    await mockNetworkImagesFor(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListView(
              children: [PostCard(post: fakePost)],
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.runAsync(() async {
        for (final e in find.byKey(const Key('post_reaction_badge_like')).evaluate()) {
          for (final i in find.descendant(of: find.byWidget(e.widget), matching: find.byType(Image)).evaluate()) {
            await precacheImage((i.widget as Image).image, i);
          }
        }
      });
      await tester.pump();
      expect(find.text('Mahmoud Ali'), findsOneWidget);
      expect(find.text('أهلاً بالجميع في الصروري'), findsOneWidget);
      expect(find.text('12'), findsOneWidget);
      await expectLater(find.byType(PostCard), matchesGoldenFile('goldens/post_card.png'));
      await tester.pumpWidget(const SizedBox());
      // flutter_cache_manager schedules a 10 s cleanup timer (CacheStore._scheduleCleanup)
      // when the avatar image is requested; let it fire so no timer outlives the test.
      await tester.pump(const Duration(seconds: 11));
    });
  });

  testWidgets('StoryViewer renders fullscreen with progress bars and navigation', (tester) async {
    await mockNetworkImagesFor(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: StoryViewerScreen(initialGroup: 0, groups: fakeGroups),
        ),
      );
      await tester.pump();
      expect(find.text('Mahmoud Ali'), findsOneWidget);
      expect(find.text('test caption'), findsOneWidget);
      await expectLater(find.byType(StoryViewerScreen), matchesGoldenFile('goldens/story_viewer.png'));

      /* tap right side -> the next item of the story shows */
      await tester.tapAt(const Offset(350, 400));
      await tester.pump();
      expect(find.text('Track - Artist'), findsOneWidget);

      /* tap left side -> back to first item */
      await tester.tapAt(const Offset(40, 400));
      await tester.pump();
      expect(find.text('test caption'), findsOneWidget);
    });
  });
}
