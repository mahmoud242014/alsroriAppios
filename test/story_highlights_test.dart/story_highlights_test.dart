import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/story_highlights.dart';

/// The highlight client talks to the routes the website agent sent. These tests pin the parsing, the
/// refusal and unknown handling, and the event id that stops a retry creating a second highlight.
void main() {
  Map<String, dynamic> ok(dynamic data) => {'statusCode': 200, 'body': {'status': 'success', 'data': data}};

  test('reads the highlight list and drops rows without an id', () async {
    final calls = <String>[];
    storyHighlightsApi = (path, {String method = 'GET', Map<String, dynamic>? body, Map<String, String>? query}) async {
      calls.add('$method $path ${query ?? {}}');
      return ok([
        {'highlight_id': 4, 'user_id': 9, 'title': 'Trip', 'count': 3, 'cover': 'x/1.jpg', 'cover_media_id': 11, 'time': '2d'},
        {'title': 'no id'},
        {'highlight_id': 5, 'title': 'Food'},
      ]);
    };
    final list = await StoryHighlightsClient().forUser('me');
    expect(list.length, 2);
    expect(list.first.id, 4);
    expect(list.first.title, 'Trip');
    expect(list.first.count, 3);
    expect(list.first.coverMediaId, 11);
    expect(list.last.id, 5);
    expect(calls.single.contains('user_id: me'), true);
  });

  test('a 404, a refusal or an unreadable answer reads as no highlights', () async {
    for (final answer in <Map<String, dynamic>>[
      {'statusCode': 404, 'body': {'status': 'error', 'message': 'not found'}},
      {'statusCode': 400, 'body': {'status': 'error', 'message': 'bad'}},
      {'statusCode': 500, 'body': null},
    ]) {
      storyHighlightsApi = (path, {String method = 'GET', Map<String, dynamic>? body, Map<String, String>? query}) async => answer;
      expect(await StoryHighlightsClient().forUser('me'), isEmpty);
    }
    storyHighlightsApi = (path, {String method = 'GET', Map<String, dynamic>? body, Map<String, String>? query}) async =>
        throw Exception('offline');
    expect(await StoryHighlightsClient().forUser('me'), isEmpty);
  });

  test('one highlight carries its stories with the expired flag', () async {
    storyHighlightsApi = (path, {String method = 'GET', Map<String, dynamic>? body, Map<String, String>? query}) async => ok({
      'highlight_id': 7,
      'title': 'Weekend',
      'count': 2,
      'stories': [
        {'media_id': 21, 'story_id': 3, 'source': 'x/a.jpg', 'is_photo': 1, 'text': 'hi', 'expired': 1},
        {'media_id': 0},
        {'media_id': 22, 'is_photo': 0, 'source': 'x/b.mp4', 'expired': 0},
      ],
    });
    final h = await StoryHighlightsClient().one(7);
    expect(h.id, 7);
    expect(h.stories.length, 2, reason: 'a story row without a media id is dropped');
    expect(h.stories.first.mediaId, 21);
    expect(h.stories.first.isPhoto, true);
    expect(h.stories.first.expired, true, reason: 'older than 24h, the URL still works');
    expect(h.stories.last.expired, false);
  });

  test('the picker pages with has_more and next_offset', () async {
    storyHighlightsApi = (path, {String method = 'GET', Map<String, dynamic>? body, Map<String, String>? query}) async {
      expect(query!['offset'], '0');
      expect(query['limit'], '30');
      return {'statusCode': 200, 'body': {'status': 'success', 'has_more': 1, 'next_offset': 1, 'data': [
        {'media_id': 31, 'is_photo': 1},
      ]}};
    };
    final c = await StoryHighlightsClient().choices();
    expect(c.stories.single.mediaId, 31);
    expect(c.hasMore, true);
    expect(c.nextOffset, 1);
  });

  test('create sends a valid event id and reports a replay as duplicate', () async {
    final bodies = <Map<String, dynamic>>[];
    storyHighlightsApi = (path, {String method = 'GET', Map<String, dynamic>? body, Map<String, String>? query}) async {
      bodies.add(body!);
      return {'statusCode': 200, 'body': {'status': 'success', 'duplicate': true, 'data': {'highlight_id': 12, 'title': 'Trip'}}};
    };
    final r = await StoryHighlightsClient().create('Trip', coverMediaId: 5);
    expect(r.done, true);
    expect(r.duplicate, true);
    expect(r.highlight?.id, 12);
    expect(bodies.single['title'], 'Trip');
    expect(bodies.single['cover_media_id'], 5);
    expect(RegExp(r'^[A-Za-z0-9_-]{8,64}$').hasMatch('${bodies.single['event_id']}'), true);
  });

  test('a retry keeps the same event id so the site cannot store it twice', () async {
    final ids = <String>[];
    var n = 0;
    storyHighlightsApi = (path, {String method = 'GET', Map<String, dynamic>? body, Map<String, String>? query}) async {
      ids.add('${body!['event_id']}');
      n++;
      if (n == 1) return {'statusCode': 500, 'body': null}; // unknown outcome
      return {'statusCode': 200, 'body': {'status': 'success', 'data': {'highlight_id': 13}}};
    };
    final client = StoryHighlightsClient();
    final first = await client.create('Trip');
    expect(first.unknown, true);
    expect(first.done, false);
    final retry = await client.create('Trip', eventId: ids.single);
    expect(retry.done, true);
    expect(ids.length, 2);
    expect(ids.first, ids.last);
  });

  test('a 4xx refusal carries the site message and is not unknown', () async {
    storyHighlightsApi = (path, {String method = 'GET', Map<String, dynamic>? body, Map<String, String>? query}) async =>
        {'statusCode': 400, 'body': {'status': 'error', 'message': 'title is required'}};
    final r = await StoryHighlightsClient().create('');
    expect(r.done, false);
    expect(r.unknown, false);
    expect(r.error, 'title is required');
  });

  test('add and remove send the media id list', () async {
    final bodies = <Map<String, dynamic>>[];
    storyHighlightsApi = (path, {String method = 'GET', Map<String, dynamic>? body, Map<String, String>? query}) async {
      bodies.add(body!);
      return ok({'highlight_id': 4});
    };
    final client = StoryHighlightsClient();
    await client.addMedia(4, [21, 22]);
    await client.removeMedia(4, [22]);
    expect(bodies.first['id'], 4);
    expect(bodies.first['media_ids'], [21, 22]);
    expect(bodies.last['media_ids'], [22]);
  });

  test('a delete carries the id and its own event id', () async {
    final bodies = <Map<String, dynamic>>[];
    storyHighlightsApi = (path, {String method = 'GET', Map<String, dynamic>? body, Map<String, String>? query}) async {
      bodies.add(body!);
      return ok({});
    };
    final r = await StoryHighlightsClient().delete(9);
    expect(r.done, true);
    expect(bodies.single['id'], 9);
    expect('${bodies.single['event_id']}'.isNotEmpty, true);
  });
    }
