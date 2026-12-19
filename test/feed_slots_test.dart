import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/utilities/feed_slots.dart';

void main() {
  /* the site's _posts.tpl: first card after the 2nd post, then every 3rd (2, 5, 8, 11 ...) */
  int adsFor(int n) => n < 2 ? 0 : 1 + (n - 2) ~/ 3;

  group('home feed follows the site: first card after the 2nd post, then every 3rd', () {
    test('a single page places ads after its 2nd, 5th, 8th, 11th ... post', () {
      for (final n in [0, 1, 2, 3, 4, 5, 6, 19, 20, 40]) {
        final pages = [n];
        final count = feedPageSlotCount(pages, true);
        final posts = <int>[], ads = <int>[];
        for (var p = 0; p < count; p++) {
          final s = feedPageSlotAt(pages, p, true);
          (s.isAd ? ads : posts).add(s.index);
        }
        expect(posts, List.generate(n, (i) => i), reason: 'n=$n');
        expect(ads, List.generate(adsFor(n), (i) => i), reason: 'n=$n');
        expect(count, n + adsFor(n), reason: 'n=$n');
      }
    });

    test('the first card lands after the 2nd post, not the 3rd', () {
      final slots = [for (var p = 0; p < feedPageSlotCount([6], true); p++) feedPageSlotAt([6], p, true)];
      expect(slots.indexOf(const FeedSlot.ad(0)), 2);
      expect(slots, [
        const FeedSlot.post(0),
        const FeedSlot.post(1),
        const FeedSlot.ad(0),
        const FeedSlot.post(2),
        const FeedSlot.post(3),
        const FeedSlot.post(4),
        const FeedSlot.ad(1),
        const FeedSlot.post(5),
      ]);
    });

    test('each loaded page restarts the counter, so page 2 does not continue page 1', () {
      // two pages of 20: ads after posts 2,5,8,11,14,17,20 of page 1 and again of page 2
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
      expect(adPosts, [2, 5, 8, 11, 14, 17, 20, 22, 25, 28, 31, 34, 37, 40]);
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
      expect(adPosts, [2, 6]);
    });

    test('a page with a single post carries no card', () {
      expect(feedPageSlotCount([1, 1], true), 2);
      for (var p = 0; p < 2; p++) {
        expect(feedPageSlotAt([1, 1], p, true).isAd, isFalse);
      }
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

    test('the old "after every 3rd" cadence can still be asked for', () {
      final slots = [for (var p = 0; p < feedPageSlotCount([9], true, first: 3); p++) feedPageSlotAt([9], p, true, first: 3)];
      expect(slots.indexOf(const FeedSlot.ad(0)), 3);
      expect(feedPageSlotCount([9], true, first: 3), 12);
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

  group('reels with a room on air', () {
    test('one live slide after the first reel, and nothing else moves', () {
      final withLive = [
        for (var i = 0; i < reelSlotCount(10, false, hasLive: true); i++)
          reelSlotAt(i, false, hasLive: true)
      ];
      expect(withLive.first, const FeedSlot.post(0));
      expect(withLive[1], const FeedSlot.live());
      expect(withLive[2], const FeedSlot.post(1));
      expect(withLive.length, 11);
    });

    test('the sponsored cadence is counted on reels only', () {
      final slots = [
        for (var i = 0; i < reelSlotCount(9, true, hasLive: true); i++)
          reelSlotAt(i, true, hasLive: true)
      ];
      /* the site's reel rule: a sponsored page after every 4th reel */
      final adAfterReels = <int>[];
      var reels = 0;
      for (final s in slots) {
        if (s.isAd) adAfterReels.add(reels);
        if (!s.isAd && !s.isLive) reels++;
      }
      expect(adAfterReels, [4, 8]);
      expect(slots.where((s) => s.isLive).length, 1);
    });

    test('no room on air leaves the pager exactly as it was', () {
      for (var i = 0; i < 12; i++) {
        expect(reelSlotAt(i, true, hasLive: false),
            feedSlotAt(i, true, every: reelAdEvery));
      }
    });

    test('a reel opened from elsewhere lands on its own page, slide or no slide', () {
      for (var reel = 0; reel < 9; reel++) {
        final page = reelPageFor(reel, true, hasLive: true);
        final slot = reelSlotAt(page, true, hasLive: true);
        expect(slot.isAd || slot.isLive, isFalse);
        expect(slot.index, reel);
      }
    });
  });
}
