import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/live_posts.dart';

/// The owner's rule: a broadcast is reachable from the reels alone. The site is being changed to
/// stop returning the broadcast's post on the home feed and on a profile; until it does, the feeds
/// drop the row themselves.
void main() {
  test('a broadcast row is recognised by the markers the site writes', () {
    expect(isLivePost({'post_id': '1', 'post_type': 'live'}), isTrue);
    expect(isLivePost({'post_id': '1', 'is_live': true}), isTrue);
    expect(isLivePost({'post_id': '1', 'live': 1}), isTrue);
    expect(isLivePost({'post_id': '1', 'room': {'post_id': '1'}}), isTrue);
  });

  test('an ordinary post is left alone', () {
    expect(isLivePost({'post_id': '2', 'post_type': 'reel'}), isFalse);
    expect(isLivePost({'post_id': '2', 'text': 'hello'}), isFalse);
    expect(isLivePost({'post_id': '2', 'live': false}), isFalse);
    expect(isLivePost(null), isFalse);
    expect(isLivePost('live'), isFalse);
  });

  test('the feed keeps its order and loses only the broadcast', () {
    final posts = [
      {'post_id': 'a', 'text': 'one'},
      {'post_id': 'b', 'post_type': 'live'},
      {'post_id': 'c', 'text': 'three'},
    ];
    expect(withoutLivePosts(posts).map((p) => p['post_id']), ['a', 'c']);
  });
}
