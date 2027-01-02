import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/live_api.dart';

/* The battle counts a douse or a comment for the side it is aimed at. The app already called the
   site's own routes; what it never sent was `target_uid`, and its `count` went as a string. */
void main() {
  late List<(String, Map<String, dynamic>)> sent;
  setUp(() {
    sent = [];
    livePost = (path, body) async {
      sent.add((path, body));
      return {
        'statusCode': 200,
        'body': {'status': 'success', 'data': {'likes': 5, 'id': 234}, 'timestamp': 1},
      };
    };
  });

  test('a douse goes to live/like as a number, aimed at the side that was picked', () async {
    await LiveApi.like('756', count: 1, targetUid: '225');
    final (path, body) = sent.single;
    expect(path, 'live/like');
    expect(body['post_id'], '756');
    expect(body['count'], 1, reason: 'a number, not "1"');
    expect(body['target_uid'], 225);
  });

  test('a comment goes to live/comment aimed at the same side', () async {
    await LiveApi.comment('756', 'test text', targetUid: '226');
    final (path, body) = sent.single;
    expect(path, 'live/comment');
    expect(body['target_uid'], 226);
  });

  test('with no side picked the field is absent, not empty', () async {
    await LiveApi.like('756');
    await LiveApi.comment('756', 'test text');
    expect(sent[0].$2.containsKey('target_uid'), isFalse);
    expect(sent[1].$2.containsKey('target_uid'), isFalse);
  });
}
