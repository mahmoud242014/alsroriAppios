import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/utilities/feed_slots.dart';

void main() {
  group('home feed follows the site: one campaign card after every 3rd post of each page', () {
    test('a single page places ads after its 3rd, 6th, 9th ... post', () {
      for (final n in [0, 1, 2, 3, 4, 5, 6, 19, 20, 40]) {
        final pages = [n];
        final count = feedPageSlotCount(pages, true);
        final posts = <int>[], ads = <int>[];
        for (var p = 0; p < count; p++) {
          final s = feedPageSlotAt(pages, p, true);
          (s.isAd ? ads : posts).add(s.index);
        }
        expect(posts, List.generate(n, (i) => i), reason: 'n=$n');
        expect(ads, List.generate(n ~/ 3, (i) => i), reason: 'n=$n');
        expect(count, n + n ~/ 3, reason: 'n=$n');
      }
    });

    test('each loaded page restarts the counter, so page 2 does not continue page 1', () {
      // two pages of 20: ads after posts 3,6,9,12,15,18 of page 1 and again of page 2
      final pages = [20, 20];
      final adPosts = <int>[];
      var postsSeen = 0;
      for (var p = 0; p < feedPageSlotCount(pages, true); p++) {
        final s = feedPageSlotAt(pages, p, true);
        if (s.isAd) {
          adPosts.add(postsSeen);
        } else {
          postsSeen++;
        }
      }
      expect(adPosts, [3, 6, 9, 12, 15, 18, 23, 26, 29, 32, 35, 38]);
    });

    test('a short first page keeps its own cadence instead of counting across the boundary', () {
      final pages = [4, 4];
      final adPosts = <int>[];
      var postsSeen = 0;
      for (var p = 0; p < feedPageSlotCount(pages, true); p++) {
        final s = feedPageSlotAt(pages, p, true);
        if (s.isAd) {
          adPosts.add(postsSeen);
        } else {
          postsSeen++;
        }
      }
      expect(adPosts, [3, 7]);
    });

    test('loading a page never moves or duplicates an earlier slot', () {
      final one = [for (var p = 0; p < feedPageSlotCount([7], true); p++) feedPageSlotAt([7], p, true)];
      final two = [for (var p = 0; p < feedPageSlotCount([7, 5], true); p++) feedPageSlotAt([7, 5], p, true)];
      expect(two.sublist(0, one.length), one);
    });

    test('ads off: plain posts only', () {
      expect(feedPageSlotCount([20, 20], false), 40);
      for (var p = 0; p < 40; p++) {
        expect(feedPageSlotAt([20, 20], p, false), FeedSlot.post(p));
      }
    });

    test('no two ads adjacent and none first', () {
      final pages = [20, 13, 0, 6];
      var prevAd = true;
      for (var p = 0; p < feedPageSlotCount(pages, true); p++) {
        final isAd = feedPageSlotAt(pages, p, true).isAd;
        expect(isAd && prevAd, isFalse, reason: 'p=$p');
        prevAd = isAd;
      }
    });
  });

  group('stories follow the site: one sponsored group at tray index 1, no interval', () {
    test('with stories the sponsored group sits right after the first one', () {
      for (final n in [1, 2, 5, 9]) {
        final count = storySlotCount(n, 1);
        expect(count, n + 1);
        expect(storySlotAt(0, n, 1), const FeedSlot.post(0));
        expect(storySlotAt(1, n, 1), const FeedSlot.ad(0));
        final posts = [for (var p = 0; p < count; p++) if (!storySlotAt(p, n, 1).isAd) storySlotAt(p, n, 1).index];
        expect(posts, List.generate(n, (i) => i), reason: 'n=$n');
      }
    });

    test('an empty tray still shows the campaign group', () {
      expect(storySlotCount(0, 1), 1);
      expect(storySlotAt(0, 0, 1), const FeedSlot.ad(0));
    });

    test('no ads: the tray is the plain story list', () {
      expect(storySlotCount(4, 0), 4);
      for (var p = 0; p < 4; p++) {
        expect(storySlotAt(p, 4, 0), FeedSlot.post(p));
      }
    });

    test('a raw group index maps to its viewer page', () {
      expect(storyPageForGroup(0, 4, 1), 0);
      expect(storyPageForGroup(1, 4, 1), 2);
      expect(storyPageForGroup(3, 4, 1), 4);
      expect(storyPageForGroup(3, 4, 0), 3);
    });

    test('the site has no interval: 9 story groups still carry exactly one ad', () {
      var ads = 0;
      for (var p = 0; p < storySlotCount(9, 1); p++) {
        if (storySlotAt(p, 9, 1).isAd) ads++;
      }
      expect(ads, 1);
    });
  });

  group('flat lists (reels, videos tab) keep the positional helper', () {
    test('one ad after every N posts, prefix-stable', () {
      for (var n = 0; n < 30; n++) {
        final a = feedSlotCount(n, true, every: 4), b = feedSlotCount(n + 1, true, every: 4);
        expect(b - a, anyOf(1, 2));
      }
      final short = [for (var p = 0; p < feedSlotCount(9, true, every: 4); p++) feedSlotAt(p, true, every: 4)];
      final long = [for (var p = 0; p < feedSlotCount(30, true, every: 4); p++) feedSlotAt(p, true, every: 4)];
      expect(long.sublist(0, short.length), short);
    });
  });
}
