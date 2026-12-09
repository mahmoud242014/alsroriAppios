import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/utilities/story_from_notification.dart';

void main() {
  test('the owner, story and media ids are read from the fields the site sends',
      () {
    final n = {
      'to_user_id': '41',
      'node_url': '903',
      'notify_id': '77',
    };
    expect(storyNotificationOwner(n), '41');
    expect(storyNotificationStoryId(n), '903');
    expect(storyNotificationMediaId(n), '77');
  });

  test('a node_url that arrives as a path still yields the story id', () {
    expect(storyNotificationStoryId({'node_url': 'story/903'}), '903');
    expect(storyNotificationStoryId({'node_url': 'stories/903/'}), '903');
    expect(
        storyNotificationStoryId(
            {'node_url': 'https://alsrori.com/story/903?ref=push'}),
        '903');
  });

  test('a bare story_id wins over node_url, and a missing number is empty', () {
    expect(storyNotificationStoryId({'story_id': '12', 'node_url': '903'}),
        '12');
    expect(storyNotificationStoryId({'node_url': 'wallet'}), '');
    expect(storyNotificationOwner({'to_user_id': ''}), '');
    expect(storyNotificationMediaId({}), '');
  });
}
