import 'package:alsrori_app/screens/feed/reels_screen.dart';
import 'package:flutter_test/flutter_test.dart';

/// A reel that is still converting: the site answers with its own message and no reel. The app has
/// to read that as "not ready yet", not as "missing", and only when the site actually said so.
void main() {
  test('the site message for a reel it is still converting is used as-is', () {
    final r = {
      'statusCode': 200,
      'body': {
        'status': 'processing',
        'message': 'الفيديو قيد المعالجة، يرجى المحاولة بعد قليل',
      },
    };
    expect(reelPendingMessage(r), 'الفيديو قيد المعالجة، يرجى المحاولة بعد قليل');
  });

  test('a message on any non-404 answer counts, whatever the field is called', () {
    expect(reelPendingMessage({'statusCode': 202, 'body': {'message': 'wait'}}), 'wait');
    expect(reelPendingMessage({'statusCode': 400, 'body': {'error': 'still encoding'}}),
        'still encoding');
    expect(reelPendingMessage({'statusCode': 500, 'body': {'msg': 'busy'}}), 'busy');
  });

  test('a reel the site says does not exist keeps the old not-available line', () {
    expect(reelPendingMessage({'statusCode': 404, 'body': {'message': 'Not found'}}), isNull);
  });

  test('an answer with no words in it is a plain failure, not a pending reel', () {
    expect(reelPendingMessage({'statusCode': 200, 'body': {'data': null}}), isNull);
    expect(reelPendingMessage({'statusCode': 500, 'body': {'message': '   '}}), isNull);
    expect(reelPendingMessage({'statusCode': 500, 'body': 'a page, not JSON'}), isNull);
    expect(reelPendingMessage({'statusCode': 500}), isNull);
  });
}
