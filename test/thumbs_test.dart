import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/utilities/functions.dart';

void main() {
  test('uses the _thumb copy where present, keeps the full address, leaves the rest alone', () {
    final d = {
      'data': [
        {
          'user_picture': 'a/full.jpg', 'user_picture_thumb': 'a/t.jpg?w=200',
          'source': 'p/full.jpg', 'source_thumb': 'p/t.jpg?w=1080',
          'thumbnail': 'v/th.jpg',
          'comments': [{'user_picture': 'c/full.jpg'}, {'user_picture': 'c2/full.jpg', 'user_picture_thumb': ''}],
          'video': {'source': 'v.mp4'},
        }
      ]
    };
    useThumbs(d);
    final m = (d['data'] as List)[0] as Map;
    expect(m['user_picture'], 'a/t.jpg?w=200');
    expect(m['user_picture_full'], 'a/full.jpg');
    expect(fullImageUrl('p/t.jpg?w=1080'), 'p/full.jpg', reason: 'viewers open the original');
    expect(fullImageUrl('never/seen.jpg'), 'never/seen.jpg');
    expect(m['source'], 'p/t.jpg?w=1080');
    expect(m['thumbnail'], 'v/th.jpg', reason: 'no _thumb sent: unchanged');
    expect(m.containsKey('thumbnail_full'), false);
    expect(((m['comments'] as List)[0] as Map)['user_picture'], 'c/full.jpg');
    expect(((m['comments'] as List)[1] as Map)['user_picture'], 'c2/full.jpg', reason: 'empty _thumb ignored');
    expect((m['video'] as Map)['source'], 'v.mp4');
  });
}
