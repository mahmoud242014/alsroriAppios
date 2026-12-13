/// Where a notification leads inside the app. Resolved from the fields the
/// site's own notification payload carries (action, node_type, node_url, url,
/// conversation_id, story_id), never from the display text.
enum NotifTarget {
  post,
  profile,
  conversation,
  story,
  space,
  spaceByName,
  photo,
  forumThread,
  wallet,
  merits,
  points,
  affiliates,
  adsCampaigns,
  /// One campaign, opened on its own native page (GET feed/ads/campaigns answers it).
  adsCampaign,
  /// The support center list, and one ticket thread. The app has native screens for both, so a
  /// support notification lands there instead of on the site's read-only page.
  support,
  ticket,
  /// The verification request screen: the app draws it natively, so an approval or a refusal
  /// lands there instead of on the site's own settings page.
  verification,
  /// A page on the site itself (market orders, attendees, admin panel): the app shows
  /// the site's own read-only page instead of guessing the payload. [NotificationTarget.id]
  /// carries the site path.
  sitePage,
  none
}

class NotificationTarget {
  final NotifTarget kind;
  final String id; // post id, username, conversation id, story id, space id, photo id, thread id
  final String spaceType; // page | group | event
  final bool openComments;
  /// Comment (or reply) id from notify_id=comment_N, when the payload carries one.
  final String commentId;
  const NotificationTarget(this.kind, [this.id = '', this.spaceType = '', this.openComments = false, this.commentId = '']);
  static const none = NotificationTarget(NotifTarget.none);
  bool get opens => kind != NotifTarget.none;
}

const _profileActions = {
  'friend_add',
  'friend_accept',
  'follow',
  'poke',
  'subscribe_user',
  'subscribe_profile',
  'gift',
  'profile_visit',
  // mention with node_type story lands on the mentioner's profile, exactly like
  // the site (url = /username); post/comment mentions carry /posts or /photos
  // URLs and are handled by those branches before this one is reached.
  'mention',
};
const _commentActions = {'comment', 'reply'};
const _commentNodes = {'post_comment', 'post_reply'};
const _photoCommentNodes = {'photo_comment', 'photo_reply'};

bool _numeric(String s) => RegExp(r'^\d+$').hasMatch(s);

/// The site path a notification points at, when every segment is a plain path segment.
NotificationTarget _sitePath(List<String> seg) {
  if (seg.isEmpty || seg.length > 4) return NotificationTarget.none;
  for (final part in seg) {
    if (part == '.' || part == '..') return NotificationTarget.none;
    if (!RegExp(r'^[A-Za-z0-9._~-]+$').hasMatch(part)) return NotificationTarget.none;
  }
  return NotificationTarget(NotifTarget.sitePage, seg.join('/'));
}

/// notify_id=comment_N from the payload URL, when present and numeric.
String _commentId(Map n) {
  try {
    final nid = Uri.parse((n['url'] ?? '').toString()).queryParameters['notify_id'] ?? '';
    return nid.startsWith('comment_') && _numeric(nid.substring(8)) ? nid.substring(8) : '';
  } catch (_) {
    return '';
  }
}

NotificationTarget resolveNotificationTarget(Map n) {
  final action = (n['action'] ?? '').toString();
  final nodeType = (n['node_type'] ?? '').toString();
  final nodeUrl = (n['node_url'] ?? '').toString();

  // mentions in a story are excluded: the site routes them to the mentioner's
  // profile (url = /username), not to the story viewer.
  if ((action == 'react_story' || nodeType == 'story') && action != 'mention') {
    final id = (n['story_id'] ?? nodeUrl).toString();
    return _numeric(id) ? NotificationTarget(NotifTarget.story, id) : NotificationTarget.none;
  }
  final conv = (n['conversation_id'] ?? '').toString();
  if (_numeric(conv)) return NotificationTarget(NotifTarget.conversation, conv);

  List<String> seg = const [];
  try {
    seg = Uri.parse((n['url'] ?? '').toString()).pathSegments.where((s) => s.isNotEmpty).toList();
  } catch (_) {}
  if (seg.isEmpty) {
    // merit_sent / merits_reminder carry the bare home URL; route them by action.
    if (action == 'merit_sent' || action == 'merits_reminder') {
      return const NotificationTarget(NotifTarget.merits);
    }
    return NotificationTarget.none;
  }

  switch (seg[0]) {
    case 'posts':
      if (seg.length >= 2 && _numeric(seg[1])) {
        final cid = _commentId(n);
        return NotificationTarget(NotifTarget.post, seg[1], '', _commentActions.contains(action) || _commentNodes.contains(nodeType), cid);
      }
      return NotificationTarget.none;
    case 'photos':
      // resolved through GET feed/photo/resolve (photo -> owning post, image, comment)
      if (seg.length >= 2 && _numeric(seg[1])) {
        final cid = _commentId(n);
        final commentish = _commentActions.contains(action) || _commentNodes.contains(nodeType) || _photoCommentNodes.contains(nodeType);
        return NotificationTarget(NotifTarget.photo, seg[1], '', commentish, cid);
      }
      return NotificationTarget.none;
    case 'messages':
      return seg.length >= 2 && _numeric(seg[1]) ? NotificationTarget(NotifTarget.conversation, seg[1]) : NotificationTarget.none;
    case 'forums':
      return seg.length >= 3 && seg[1] == 'thread' && _numeric(seg[2]) ? NotificationTarget(NotifTarget.forumThread, seg[2]) : NotificationTarget.none;
    case 'wallet':
      // /wallet and /wallet/payments: read-only wallet overview
      return const NotificationTarget(NotifTarget.wallet);
    case 'settings':
      if (seg.length >= 2 && seg[1] == 'points') return const NotificationTarget(NotifTarget.points);
      if (seg.length >= 2 && seg[1] == 'affiliates') return const NotificationTarget(NotifTarget.affiliates);
      if (seg.length >= 2 && seg[1] == 'verification') return const NotificationTarget(NotifTarget.verification);
      /* any other settings page (market dashboard ...) exists only on the site */
      return _sitePath(seg);
    case 'support':
      /* the site's support notification points at /support/tickets/<id>; the list itself is
         /support. Both have native screens now, so neither goes to the site page. */
      final tid = seg.length >= 3 && seg[1] == 'tickets' && _numeric(seg[2]) ? seg[2] : '';
      if (tid.isNotEmpty) return NotificationTarget(NotifTarget.ticket, tid);
      return const NotificationTarget(NotifTarget.support);
    case 'ads':
      if (seg.length == 1) return const NotificationTarget(NotifTarget.adsCampaigns);
      if (seg.length == 2 && _numeric(seg[1])) return NotificationTarget(NotifTarget.adsCampaign, seg[1]);
      return _sitePath(seg);
    case 'events':
      return seg.length >= 2 && _numeric(seg[1]) ? NotificationTarget(NotifTarget.space, seg[1], 'event') : NotificationTarget.none;
    case 'pages':
    case 'groups':
      // the payload only has the name slug; the app resolves it to an id through
      // GET feed/space/resolve (limited to names in the viewer's own notifications)
      if (seg.length >= 2 && RegExp(r'^[A-Za-z0-9._-]+$').hasMatch(seg[1])) {
        return NotificationTarget(NotifTarget.spaceByName, seg[1], seg[0] == 'pages' ? 'page' : 'group');
      }
      return NotificationTarget.none;
    default:
      // admin panel, market orders, support tickets and anything else without a native screen
      // open the site's own page read-only instead of doing nothing.
      if (seg.length == 1 && _profileActions.contains(action) && !_numeric(seg[0])) {
        return NotificationTarget(NotifTarget.profile, seg[0]);
      }
      return _sitePath(seg);
  }
}
