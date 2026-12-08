import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/story_from_notification.dart';
import 'package:alsrori_app/utilities/story_highlights.dart';

/// A reaction notification names a story; a highlight keeps that story after it leaves the tray,
/// so the notification has to be able to open the highlight that holds it.
Map<String, dynamic> _env(dynamic data) => {
      'statusCode': 200,
      'body': {'status': 'success', 'data': data}
    };

Map<String, dynamic> _story(int id, int media) => {
      'media_id': media,
      'story_id': id,
      'source': 'https://alsrori.com/content/uploads/stories/$media.jpg',
      'is_photo': true,
      'text': 'hi',
      'time': '2h',
    };

void main() {
  late Future<Map<String, dynamic>> Function(String,
      {String method, Map<String, dynamic>? body, Map<String, String>? query}) original;

  setUpAll(() => original = storyHighlightsApi);
  tearDown(() => storyHighlightsApi = original);

  test('the owner comes from whichever id key the payload carries', () {
    expect(storyNotificationOwner({'user_id': 12}), '12');
    expect(storyNotificationOwner({'notifier_id': '9'}), '9');
    expect(storyNotificationOwner({'user_id': '', 'sender_id': '4'}), '4');
    expect(storyNotificationOwner({'user_id': 'mahmoud'}), '');
  });

  test('a story inside a highlight is found in the list answer', () async {
    storyHighlightsApi = (path,
        {String method = 'GET',
        Map<String, dynamic>? body,
        Map<String, String>? query}) async {
      if (path == 'feed/stories/highlights') {
        return _env([
          {'id': 3, 'title': 'Trip', 'stories': [_story(41, 7), _story(42, 8)]}
        ]);
      }
      return _env(null);
    };
    final found = await highlightForStory(storyId: '42', ownerId: '12');
    expect(found, isNotNull);
    expect(found!.index, 1, reason: 'the reacted story, not the first one');
    expect(found.group['name'], 'Trip');
    expect((found.group['items'] as List).length, 2);
  });

  test('a highlight whose stories are not in the list answer is read once', () async {
    var detailReads = 0;
    storyHighlightsApi = (path,
        {String method = 'GET',
        Map<String, dynamic>? body,
        Map<String, String>? query}) async {
      if (path == 'feed/stories/highlights') {
        return _env([
          {'id': 5, 'title': 'Empty in the list', 'count': 1}
        ]);
      }
      if (path == 'feed/stories/highlight') {
        detailReads++;
        expect(query?['id'], '5');
        return _env({'id': 5, 'title': 'Empty in the list', 'stories': [_story(77, 9)]});
      }
      return _env(null);
    };
    final found = await highlightForStory(storyId: '77', ownerId: '12');
    expect(found, isNotNull);
    expect(detailReads, 1);
    expect(found!.index, 0);
  });

  test('a highlight id in the story slot opens that highlight', () async {
    storyHighlightsApi = (path,
        {String method = 'GET',
        Map<String, dynamic>? body,
        Map<String, String>? query}) async {
      if (path == 'feed/stories/highlights') return _env([]);
      if (path == 'feed/stories/highlight') {
        return _env({'id': 31, 'title': 'Direct', 'stories': [_story(90, 3)]});
      }
      return _env(null);
    };
    final found = await highlightForStory(storyId: '31', ownerId: '12');
    expect(found, isNotNull);
    expect(found!.group['name'], 'Direct');
  });

  test('nothing that holds the story answers null, never a wrong highlight', () async {
    storyHighlightsApi = (path,
        {String method = 'GET',
        Map<String, dynamic>? body,
        Map<String, String>? query}) async {
      if (path == 'feed/stories/highlights') {
        return _env([
          {'id': 3, 'title': 'Trip', 'stories': [_story(41, 7)]}
        ]);
      }
      return _env({'id': 3, 'title': 'Trip', 'stories': [_story(41, 7)]});
    };
    expect(await highlightForStory(storyId: '999', ownerId: '12'), isNull);
    expect(await highlightForStory(storyId: '', ownerId: '12'), isNull);
  });

  test('a refused route is not an error the tap has to handle', () async {
    storyHighlightsApi = (path,
            {String method = 'GET',
            Map<String, dynamic>? body,
            Map<String, String>? query}) async =>
        {'statusCode': 400, 'body': {'status': 'error'}};
    expect(await highlightForStory(storyId: '42', ownerId: '12'), isNull);
  });
}
