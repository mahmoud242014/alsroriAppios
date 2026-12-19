/// Maps a feed list position (after the header row) to a post or a sponsored slot.
/// One sponsored slot follows every [every] posts. Placement depends only on the
/// position, so loading more posts never moves or duplicates earlier slots.
class FeedSlot {
  final bool isAd;
  final bool isLive;
  final int index; // post index, or ad ordinal when isAd
  const FeedSlot.post(this.index)
      : isAd = false,
        isLive = false;
  const FeedSlot.ad(this.index)
      : isAd = true,
        isLive = false;

  /// The one slide that opens a room that is on air, in the reels pager.
  const FeedSlot.live()
      : isAd = false,
        isLive = true,
        index = 0;

  @override
  bool operator ==(Object other) =>
      other is FeedSlot &&
      other.isAd == isAd &&
      other.isLive == isLive &&
      other.index == index;
  @override
  int get hashCode => Object.hash(isAd, isLive, index);
}

/// Home feed, matching the site's own template (_posts.tpl): the first campaign card comes
/// after the 2nd post of each loaded page, then after every 3rd post after that (2, 5, 8, 11,
/// 14 ... inside that page), campaigns cycled in order. The counter restarts on every loaded
/// page. The site has no ad-frequency setting for the feed or the stories tray.
const int feedAdEvery = 3;
const int feedFirstAdAfter = 2;
const int reelAdEvery = 4; // reels: one sponsored page after every 4 reels (server config overrides)

int feedSlotCount(int postCount, bool showAds, {int every = feedAdEvery, int? first}) {
  if (!showAds) return postCount;
  final f = first ?? every;
  return postCount + _pageAdCount(postCount, every, f);
}

/// [position] is 0-based within the slots, 0 <= position < feedSlotCount.
/// [first] is how many posts come before the first ad (defaults to [every], one ad after every
/// [every] posts); the home feed passes 2 for the site's "2, then every 3rd" cadence.
FeedSlot feedSlotAt(int position, bool showAds, {int every = feedAdEvery, int? first}) {
  if (!showAds) return FeedSlot.post(position);
  final f = first ?? every;
  var within = position, post = 0, ad = 0, nextAdAfter = f;
  final total = _pageAdCount(post + within, every, f); /* upper bound, refined below */
  while (within > 0) {
    if (ad < total && post == nextAdAfter) {
      ad++;
      nextAdAfter += every;
    } else {
      post++;
    }
    within--;
  }
  if (post == nextAdAfter) return FeedSlot.ad(ad);
  return FeedSlot.post(post);
}

/// Page-aware feed placement: the site restarts its counter on every loaded page, so a page of
/// 20 posts carries ads after its own 2nd, 5th, 8th ... post instead of continuing across pages.
/// [pageSizes] holds the post count of each page in load order.
int _pageAdCount(int size, int every, int first) => size < first ? 0 : 1 + (size - first) ~/ every;

int feedPageSlotCount(List<int> pageSizes, bool showAds,
    {int every = feedAdEvery, int first = feedFirstAdAfter}) {
  var posts = 0, ads = 0;
  for (final size in pageSizes) {
    posts += size;
    if (showAds) ads += _pageAdCount(size, every, first);
  }
  return posts + ads;
}

FeedSlot feedPageSlotAt(List<int> pageSizes, int position, bool showAds,
    {int every = feedAdEvery, int first = feedFirstAdAfter}) {
  if (!showAds) return FeedSlot.post(position);
  var slotsBefore = 0, postsBefore = 0, adsBefore = 0;
  for (final size in pageSizes) {
    final ads = _pageAdCount(size, every, first);
    final pageSlots = size + ads;
    if (position < slotsBefore + pageSlots) {
      /* walk the page slot by slot: it is small, and this keeps the "2, then every 3rd" rule
         readable instead of arithmetic that has to be re-derived for the irregular first step */
      var within = position - slotsBefore;
      var post = 0, ad = 0, nextAdAfter = first;
      while (within > 0) {
        if (ad < ads && post == nextAdAfter) {
          ad++;
          nextAdAfter += every;
        } else if (post < size) {
          post++;
        } else {
          break;
        }
        within--;
      }
      if (ad < ads && post == nextAdAfter) return FeedSlot.ad(adsBefore + ad);
      return FeedSlot.post(postsBefore + post);
    }
    slotsBefore += pageSlots;
    postsBefore += size;
    adsBefore += ads;
  }
  return FeedSlot.post(postsBefore + (position - slotsBefore));
}

/// Stories, matching the site: no ad interval. The stories campaigns are spliced in as
/// their own story groups starting at tray index 1, right after the viewer's own story,
/// or from index 0 when the tray has no stories yet.
int storySlotCount(int groupCount, int adCount) => groupCount + adCount;

int _storyAdStart(int groupCount) => groupCount == 0 ? 0 : 1;

/// [position] is 0-based within the tray/viewer pages, 0 <= position < storySlotCount.
FeedSlot storySlotAt(int position, int groupCount, int adCount) {
  if (adCount <= 0) return FeedSlot.post(position);
  final start = _storyAdStart(groupCount);
  if (position >= start && position < start + adCount) return FeedSlot.ad(position - start);
  return FeedSlot.post(position < start ? position : position - adCount);
}

/// Page index inside the viewer for a raw group index.
int storyPageForGroup(int group, int groupCount, int adCount) {
  if (adCount <= 0) return group;
  final start = _storyAdStart(groupCount);
  return group < start ? group : group + adCount;
}

/// Reels: while a room is on air, one live slide sits after the first reel. The sponsored cadence
/// is counted on reels only, so the live slide never shifts which reel an ad follows.
const int reelLiveAfter = 1;

int reelSlotCount(int reelCount, bool showAds,
        {bool hasLive = false, int every = reelAdEvery}) =>
    feedSlotCount(reelCount, showAds, every: every) +
    (hasLive && reelCount > 0 ? 1 : 0);

FeedSlot reelSlotAt(int position, bool showAds,
    {bool hasLive = false, int every = reelAdEvery}) {
  if (!hasLive) return feedSlotAt(position, showAds, every: every);
  if (position == reelLiveAfter) return const FeedSlot.live();
  return feedSlotAt(position > reelLiveAfter ? position - 1 : position, showAds,
      every: every);
}

/// The page a given reel sits on, so a reel opened from anywhere else lands on its own page.
int reelPageFor(int reelIndex, bool showAds,
    {bool hasLive = false, int every = reelAdEvery}) {
  final slots = reelSlotCount(reelIndex + 1, showAds, hasLive: hasLive, every: every);
  for (var p = 0; p < slots; p++) {
    final s = reelSlotAt(p, showAds, hasLive: hasLive, every: every);
    if (!s.isAd && !s.isLive && s.index == reelIndex) return p;
  }
  return 0;
}
