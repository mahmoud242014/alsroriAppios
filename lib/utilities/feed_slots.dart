/// Maps a feed list position (after the header row) to a post or a sponsored slot.
/// One sponsored slot follows every [every] posts. Placement depends only on the
/// position, so loading more posts never moves or duplicates earlier slots.
class FeedSlot {
  final bool isAd;
  final int index; // post index, or ad ordinal when isAd
  const FeedSlot.post(this.index) : isAd = false;
  const FeedSlot.ad(this.index) : isAd = true;

  @override
  bool operator ==(Object other) => other is FeedSlot && other.isAd == isAd && other.index == index;
  @override
  int get hashCode => Object.hash(isAd, index);
}

/// Home feed, matching what the site hardcodes: one campaign card after every 3rd
/// post of each loaded page (3, 6, 9 ... inside that page), campaigns cycled in order.
/// The site has no ad-frequency setting for the feed or the stories tray.
const int feedAdEvery = 3;
const int reelAdEvery = 4; // reels: one sponsored page after every 4 reels (server config overrides)

int feedSlotCount(int postCount, bool showAds, {int every = feedAdEvery}) =>
    showAds ? postCount + postCount ~/ every : postCount;

/// [position] is 0-based within the slots, 0 <= position < feedSlotCount.
FeedSlot feedSlotAt(int position, bool showAds, {int every = feedAdEvery}) {
  if (!showAds) return FeedSlot.post(position);
  final block = every + 1;
  if (position % block == every) return FeedSlot.ad(position ~/ block);
  return FeedSlot.post(position - position ~/ block);
}

/// Page-aware feed placement: the site restarts the 3-post counter on every loaded page,
/// so a page of 20 posts carries ads after its own 3rd, 6th ... post instead of continuing
/// the count across pages. [pageSizes] holds the post count of each page in load order.
int feedPageSlotCount(List<int> pageSizes, bool showAds, {int every = feedAdEvery}) {
  var posts = 0, ads = 0;
  for (final size in pageSizes) {
    posts += size;
    if (showAds) ads += size ~/ every;
  }
  return posts + ads;
}

FeedSlot feedPageSlotAt(List<int> pageSizes, int position, bool showAds, {int every = feedAdEvery}) {
  if (!showAds) return FeedSlot.post(position);
  final block = every + 1;
  var slotsBefore = 0, postsBefore = 0, adsBefore = 0;
  for (final size in pageSizes) {
    final pageSlots = size + size ~/ every;
    if (position < slotsBefore + pageSlots) {
      final within = position - slotsBefore;
      if (within % block == every) return FeedSlot.ad(adsBefore + within ~/ block);
      return FeedSlot.post(postsBefore + within - within ~/ block);
    }
    slotsBefore += pageSlots;
    postsBefore += size;
    adsBefore += size ~/ every;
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
