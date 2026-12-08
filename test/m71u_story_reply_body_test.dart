import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/widgets/story_reply_box.dart';

/// A campaign ad story is not a stories row: the site resolves its advertiser from campaign_id,
/// so a campaign id must never travel in story_id.
void main() {
  test('a real story goes by its media id, or its story id when there is no media', () {
    expect(
        storyReplyBody(message: 'hi', eventId: 'e1', mediaId: 77, storyId: '41'),
        {'message': 'hi', 'event_id': 'e1', 'media_id': 77});
    expect(
        storyReplyBody(message: 'hi', eventId: 'e1', mediaId: 0, storyId: '41'),
        {'message': 'hi', 'event_id': 'e1', 'story_id': 41});
  });

  test('a campaign ad story sends campaign_id as its own field and no story id', () {
    final body = storyReplyBody(
        message: 'hi', eventId: 'e1', mediaId: 0, storyId: '9', campaignId: '12');
    expect(body['campaign_id'], 12);
    expect(body.containsKey('story_id'), isFalse,
        reason: 'the site will not fall back from a story id that does not resolve');
    expect(body.containsKey('media_id'), isFalse);
  });

  test('an empty or non numeric id is left out rather than sent as a wrong field', () {
    expect(storyReplyBody(message: 'hi', eventId: 'e1'),
        {'message': 'hi', 'event_id': 'e1'});
    expect(storyReplyBody(message: 'hi', eventId: 'e1', storyId: 'abc'),
        {'message': 'hi', 'event_id': 'e1'});
    expect(
        storyReplyBody(message: 'hi', eventId: 'e1', campaignId: 'ad_12'),
        {'message': 'hi', 'event_id': 'e1'});
  });
}
