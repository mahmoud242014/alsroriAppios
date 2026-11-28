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

const int feedAdEvery = 5;
const int reelAdEvery = 4; // reels: one sponsored page after every 4 reels
const int storyAdEvery = 3; // stories: one sponsored page after every 3 story groups

int feedSlotCount(int postCount, bool showAds, {int every = feedAdEvery}) =>
    showAds ? postCount + postCount ~/ every : postCount;

/// [position] is 0-based within the slots, 0 <= position < feedSlotCount.
FeedSlot feedSlotAt(int position, bool showAds, {int every = feedAdEvery}) {
  if (!showAds) return FeedSlot.post(position);
  final block = every + 1;
  if (position % block == every) return FeedSlot.ad(position ~/ block);
  return FeedSlot.post(position - position ~/ block);
}
