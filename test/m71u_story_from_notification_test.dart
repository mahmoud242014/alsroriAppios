import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/story_from_notification.dart';
import 'package:alsrori_app/utilities/story_highlights.dart';

/// A reaction notification names a story and its media; a highlight keeps that story after it
/// leaves the tray, so the notification has to open the highlight that holds it.
Map<String, dynamic> _env(dynamic data) => {
      'statusCode': 200,
      'body': {'status': 'success', 'data': data}
    };

Map<String, dynamic> _story(int storyId, int mediaId) => {
      'media_id': mediaId,
      'story_id': storyId,
      'source': 'https://alsrori.com/content/uploads/stories/$mediaId.jpg',
      'is_photo': true,
      'text': 'hi',
      'time': '2h',
    };

void main() {
  late Future<Map<String, dynamic>> Function(String,
      {String method, Map<String, dynamic>? body, Map<String, String>? query}) original;

  setUpAll(() => original = storyHighlightsApi);
  tearDown(() => storyHighlightsApi = original);

  test('the payload is read by the keys the site actually sends', () {
    final n = {
      'action': 'react_love',
      'to_user_id': '12',
      'from_user_id': '34',
      'node_url': '41',
      'notify_id': '7',
    };
    expect(storyNotificationOwner(n), '12', reason: 'the story owner is to_user_id');
    expect(storyNotificationStoryId(n), '41', reason: 'node_url carries the story id');
    expect(storyNotificationMediaId(n), '7', reason: 'notify_id carries the media id');
    /* the keys that never arrive must not be mistaken for owners */
    expect(storyNotificationOwner({'user_id': '12', 'sender_id': '9'}), '');
    expect(storyNotificationStoryId({'node_url': ''}), '');
  });

  test('the highlight holding the story is opened at that story', () async {
    storyHighlightsApi = (path,
        {String method = 'GET',
        Map<String, dynamic>? body,
        Map<String, String>? query}) async {
      if (path == 'feed/stories/highlights') {
        return _env([
          {'id': 3, 'title': 'Trip', 'stories': [_story(40, 6), _story(41, 7)]}
        ]);
      }
      return _env(null);
    };
    final found =
        await highlightForStory(storyId: '41', mediaId: '7', ownerId: '12');
    expect(found, isNotNull);
    expect(found!.index, 1, reason: 'the reacted story, not the first one');
    expect(found.group['name'], 'Trip');
  });

  test('the media id finds it when the payload carried no story id', () async {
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
        expect(query?['id'], '5');
        return _env({'id': 5, 'title': 'Empty in the list', 'stories': [_story(0, 7)]});
      }
      return _env(null);
    };
    final found = await highlightForStory(storyId: '', mediaId: '7', ownerId: '12');
    expect(found, isNotNull);
    expect(found!.group['name'], 'Empty in the list');
  });

  test('a highlight that does not hold the story is never opened', () async {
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
    expect(await highlightForStory(storyId: '999', mediaId: '999', ownerId: '12'), isNull);
    expect(await highlightForStory(storyId: '41', mediaId: '7', ownerId: ''), isNull,
        reason: 'no owner means no list to read');
  });

  test('a refused route is not an error the tap has to handle', () async {
    storyHighlightsApi = (path,
            {String method = 'GET',
            Map<String, dynamic>? body,
            Map<String, String>? query}) async =>
        {'statusCode': 400, 'body': {'status': 'error'}};
    expect(await highlightForStory(storyId: '41', mediaId: '7', ownerId: '12'), isNull);
  });
}
