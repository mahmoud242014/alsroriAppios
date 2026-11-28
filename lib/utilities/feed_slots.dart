/// Maps a feed list position (after the header row) to a post or a sponsored slot.
/// One sponsored slot follows every [every] posts. Placement depends only on the
/// position, so loading more posts never moves or duplicates earlier slots.
class FeedSlot {
  final bool isAd;
  final int index; // post index, or ad ordinal when isAd
  const FeedSlot.post(this.index) : isAd = false;
  const FeedSlot.ad(this.index) : isAd = true;

  @override
  bool operator ==(Object o) => o is FeedSlot && o.isAd == isAd && o.index == index;
  @override
  int get hashCode => Object.hash(isAd, index);
}

const int feedAdEvery = 5;

int feedSlotCount(int postCount, bool showAds) => showAds ? postCount + postCount ~/ feedAdEvery : postCount;

/// [position] is 0-based within the slots, 0 <= position < feedSlotCount.
FeedSlot feedSlotAt(int position, bool showAds) {
  if (!showAds) return FeedSlot.post(position);
  final block = feedAdEvery + 1;
  if (position % block == feedAdEvery) return FeedSlot.ad(position ~/ block);
  return FeedSlot.post(position - position ~/ block);
}
