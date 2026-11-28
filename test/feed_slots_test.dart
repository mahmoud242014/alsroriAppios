import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/utilities/feed_slots.dart';

void main() {
  test('every post appears exactly once, in order, with ads after every 5 posts', () {
    for (var n = 0; n <= 60; n++) {
      final count = feedSlotCount(n, true);
      final posts = <int>[];
      final ads = <int>[];
      for (var p = 0; p < count; p++) {
        final s = feedSlotAt(p, true);
        (s.isAd ? ads : posts).add(s.index);
      }
      expect(posts, List.generate(n, (i) => i), reason: 'n=$n');
      expect(ads, List.generate(n ~/ 5, (i) => i), reason: 'n=$n');
    }
  });

  test('one more post adds 1 or 2 slots; a short feed is a prefix of a longer one', () {
    for (var n = 0; n < 60; n++) {
      final a = feedSlotCount(n, true), b = feedSlotCount(n + 1, true);
      expect(b - a, anyOf(1, 2));
    }
    // a prefix of a longer feed is identical to the shorter feed
    final short = [for (var p = 0; p < feedSlotCount(12, true); p++) feedSlotAt(p, true)];
    final long = [for (var p = 0; p < feedSlotCount(40, true); p++) feedSlotAt(p, true)];
    expect(long.sublist(0, short.length), short);
  });

  test('ads off: plain posts only', () {
    expect(feedSlotCount(12, false), 12);
    for (var p = 0; p < 12; p++) {
      expect(feedSlotAt(p, false), FeedSlot.post(p));
    }
  });

  test('no two ads adjacent and none first', () {
    var prevAd = true; // position 0 must be a post
    for (var p = 0; p < feedSlotCount(60, true); p++) {
      final isAd = feedSlotAt(p, true).isAd;
      expect(isAd && prevAd, isFalse, reason: 'p=$p');
      prevAd = isAd;
    }
  });
}
