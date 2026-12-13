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
  /// A live stream starting (not a story): the app's own live room.
  liveStream,
  /// One marketplace order, and the order lists.
  marketOrder,
  marketOrders,
  /// Nothing in the app can show this yet. It lands on a native card that names the action, so
  /// nothing is silently dropped and the set of things still missing stays visible.
  unsupported,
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
/// What a notification becomes when nothing in the app can place it: the native card, carrying the
/// action verbatim so the missing screen can be read off the phone. A path is kept only when the
/// action is empty, which happens on rows the site wrote by hand.
NotificationTarget _unplaced(String action, List<String> seg) {
  if (action.isNotEmpty) return NotificationTarget(NotifTarget.unsupported, action);
  if (seg.isEmpty || seg.length > 4) return NotificationTarget(NotifTarget.none);
  for (final part in seg) {
    if (part == '.' || part == '..') return NotificationTarget(NotifTarget.none);
    if (!RegExp(r'^[A-Za-z0-9._~-]+$').hasMatch(part)) return NotificationTarget(NotifTarget.none);
  }
  return NotificationTarget(NotifTarget.unsupported, seg.join('/'));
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

/// The first plain number among [values], where a value may be an id or a URL: the last numeric
/// path segment of a URL is the id in every shape the site sends.
String _firstNumeric(List<dynamic> values) {
  for (final value in values) {
    final raw = (value ?? '').toString().trim();
    if (_numeric(raw)) return raw;
    try {
      final parts = Uri.parse(raw).pathSegments.where((x) => x.isNotEmpty).toList();
      for (final part in parts.reversed) {
        if (_numeric(part)) return part;
      }
    } catch (_) {/* not a URL and not a number: try the next value */}
  }
  return '';
}

/// What the action alone settles, before any URL is looked at.
///
/// Returns null when the action does not decide it and the URL still has to be read: profiles,
/// posts, comments, reactions, reviews of pages and groups all carry their target in the path.
NotificationTarget? _byAction(String action, Map n, String nodeType, String nodeUrl, List<String> seg) {
  final id = _firstNumeric([n['node_id'], nodeUrl, n['url']]);
  switch (action) {
    /* an internal job result, not a message to the person: nothing to open, nothing to say */
    case 'video_converted':
      return const NotificationTarget(NotifTarget.none);

    case 'chat_message':
    case 'chat_message_paid':
    case 'paid_message':
      final conv = (n['conversation_id'] ?? '').toString();
      return _numeric(conv) ? NotificationTarget(NotifTarget.conversation, conv) : null;

    case 'live_stream':
      return id.isEmpty
          ? NotificationTarget(NotifTarget.unsupported, action)
          : NotificationTarget(NotifTarget.liveStream, id);

    case 'ads_campaign_approved':
    case 'ads_campaign_declined':
    case 'ads_campaign_added':
    case 'ads_campaign_edited':
      return id.isEmpty
          ? const NotificationTarget(NotifTarget.adsCampaigns)
          : NotificationTarget(NotifTarget.adsCampaign, id);

    case 'market_order':
    case 'market_order_status_updated':
    case 'market_order_tracking_updated':
    case 'market_order_delivered':
    case 'market_order_delivered_buyer_system':
    case 'market_order_delivered_seller_system':
    case 'market_outofstock':
      if (id.isNotEmpty) return NotificationTarget(NotifTarget.marketOrder, id);
      return NotificationTarget(NotifTarget.marketOrders, seg.contains('sales') ? 'sales' : '');

    case 'money_sent':
    case 'tip_sent':
    case 'wallet_pin_reset_approved':
    case 'wallet_pin_reset_declined':
    case 'wallet_pin_reset_requested':
    case 'bank_transfer_approved':
    case 'bank_transfer_declined':
    case 'wallet_withdrawal_approved':
    case 'wallet_withdrawal_declined':
    case 'funding_withdrawal_approved':
    case 'funding_withdrawal_declined':
    case 'monetization_withdrawal_approved':
    case 'monetization_withdrawal_declined':
      return const NotificationTarget(NotifTarget.wallet);

    case 'affiliates_withdrawal_approved':
    case 'affiliates_withdrawal_declined':
      return const NotificationTarget(NotifTarget.affiliates);

    case 'points_withdrawal_approved':
    case 'points_withdrawal_declined':
      return const NotificationTarget(NotifTarget.points);

    case 'verification_request_approved':
    case 'verification_request_declined':
    case 'verification_request_page_approved':
    case 'verification_request_page_declined':
      return const NotificationTarget(NotifTarget.verification);

    case 'support_ticket_created':
    case 'support_ticket_replied':
    case 'support_ticket_updated':
      return id.isEmpty
          ? const NotificationTarget(NotifTarget.support)
          : NotificationTarget(NotifTarget.ticket, id);

    case 'post_review':
    case 'post_review_reply':
    case 'pending_post':
    case 'pending_post_approved':
    case 'paid_post':
      return id.isEmpty ? null : NotificationTarget(NotifTarget.post, id);

    /* admin moderation has no native screen yet: it says so rather than pretending */
    case 'pending_user':
    case 'pending_user_approved':
      return NotificationTarget(NotifTarget.unsupported, action);
  }
  return null;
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

  /* The action string is the only reliable discriminator: node_type in real rows is empty, a
     post, a story, a page title or even an amount. So the action decides first, and the URL is
     only used to recover an id the action needs. */
  final byAction = _byAction(action, n, nodeType, nodeUrl, seg);
  if (byAction != null) return byAction;

  if (seg.isEmpty) {
    /* merits carry the bare home URL, so with no path the action is all there is */
    if (action == 'merit_sent' || action == 'merit_received' || action == 'merits_reminder') {
      return const NotificationTarget(NotifTarget.merits);
    }
    /* an action with nothing to open is still a notification the person can see: it says so
       rather than doing nothing when tapped */
    return action.isEmpty ? NotificationTarget.none : NotificationTarget(NotifTarget.unsupported, action);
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
      if (seg.length >= 2 && seg[1] == 'merits') return const NotificationTarget(NotifTarget.merits);
      if (seg.length >= 2 && seg[1] == 'affiliates') return const NotificationTarget(NotifTarget.affiliates);
      if (seg.length >= 2 && seg[1] == 'verification') return const NotificationTarget(NotifTarget.verification);
      /* any other settings page (market dashboard ...) exists only on the site */
      return _unplaced(action, seg);
    case 'support':
      /* the site's support notification points at /support/tickets/<id>; the list itself is
         /support. Both have native screens now, so neither goes to the site page. */
      final tid = seg.length >= 3 && seg[1] == 'tickets' && _numeric(seg[2]) ? seg[2] : '';
      if (tid.isNotEmpty) return NotificationTarget(NotifTarget.ticket, tid);
      return const NotificationTarget(NotifTarget.support);
    case 'ads':
      if (seg.length == 1) return const NotificationTarget(NotifTarget.adsCampaigns);
      if (seg.length == 2 && _numeric(seg[1])) return NotificationTarget(NotifTarget.adsCampaign, seg[1]);
      return _unplaced(action, seg);
    case 'market':
      if (seg.length >= 2 && seg[1] == 'orders') return const NotificationTarget(NotifTarget.marketOrders);
      if (seg.length >= 2 && seg[1] == 'sales') return NotificationTarget(NotifTarget.marketOrders, 'sales');
      return _unplaced(action, seg);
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
      return _unplaced(action, seg);
  }
}
