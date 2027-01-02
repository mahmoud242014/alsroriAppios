import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/story_highlights.dart';

/* The site names a story's media `s:84` and an old highlight's photo `p:11`. The picker read it
   with int.tryParse, got null, dropped the row, and told the member he had no stories to put in a
   highlight - while his own story was 18.6 hours old and perfectly alive. */
void main() {
  late Map<String, dynamic>? answer;
  setUp(() {
    /* the client reads the site the way the site answers: an envelope with a status code, and the
       route's own body inside it */
    storyHighlightsApi = (path,
            {String method = 'GET', Map<String, dynamic>? body, Map<String, String>? query}) async =>
        {'statusCode': 200, 'body': answer ?? const {}};
  });

  Future<List<HighlightStory>> choices(Map<String, dynamic> body) async {
    answer = body;
    final page = await StoryHighlightsClient().choices();
    return page.stories;
  }

  test('a story the site names s:84 is a story, not an empty list', () async {
    final rows = await choices({
      'status': 'success',
      'data': [
        {
          'media_id': 's:84',
          'story_id': 49,
          'time': '2027-01-01 12:42:17',
          'kind': 'story',
          'expired': 0,
        },
      ],
    });
    expect(rows.length, 1);
    expect(rows.first.mediaId, 84);
    expect(rows.first.storyId, 49);
    expect(rows.first.expired, isFalse);
  });

  test('an old highlight photo p:11 reads the same way', () async {
    final rows = await choices({
      'status': 'success',
      'data': [
        {'media_id': 'p:11', 'expired': 1},
      ],
    });
    expect(rows.single.mediaId, 11);
    expect(rows.single.expired, isTrue);
  });

  test('a plain number still reads as a number', () async {
    final rows = await choices({
      'status': 'success',
      'data': [
        {'media_id': 84},
      ],
    });
    expect(rows.single.mediaId, 84);
  });
}
