/// A broadcast is published by the site as a post, and the owner's rule is that the broadcast is
/// reachable from the reels alone: not from the home feed and not from a profile. The site is being
/// changed to stop returning them there; until it does, every feed drops the row itself, so a live
/// never appears twice.
///
/// The check reads the markers a post row can carry rather than one assumed key: an unknown row is
/// an ordinary post, and a row that says live in any of the ways the site writes it is dropped.
bool isLivePost(Object? post) {
  if (post is! Map) return false;
  for (final k in const ['post_type', 'type', 'kind', 'post_kind', 'format']) {
    if ('${post[k] ?? ''}'.toLowerCase() == 'live') return true;
  }
  for (final k in const ['is_live', 'live', 'isLive', 'on_air', 'isLiveNow']) {
    final v = post[k];
    if (v == true || v == 1 || v == '1' || v == 'true') return true;
  }
  for (final k in const ['live_room', 'room', 'live']) {
    final v = post[k];
    if (v is Map && v.isNotEmpty) return true;
  }
  return false;
}

/// The same list without its broadcasts, for the feeds that must not carry one.
List<dynamic> withoutLivePosts(List<dynamic> posts) =>
    posts.where((p) => !isLivePost(p)).toList();
