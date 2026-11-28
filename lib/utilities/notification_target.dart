/// Where a notification leads inside the app. Resolved from the fields the
/// site's own notification payload carries (action, node_type, node_url, url,
/// conversation_id, story_id), never from the display text.
enum NotifTarget { post, profile, conversation, story, space, spaceByName, none }

class NotificationTarget {
  final NotifTarget kind;
  final String id; // post id, username, conversation id, story id, space id
  final String spaceType; // page | group | event
  final bool openComments;
  /// Comment (or reply) id from notify_id=comment_N, when the payload carries one.
  final String commentId;
  const NotificationTarget(this.kind, [this.id = '', this.spaceType = '', this.openComments = false, this.commentId = '']);
  static const none = NotificationTarget(NotifTarget.none);
  bool get opens => kind != NotifTarget.none;
}

const _profileActions = {'friend_add', 'friend_accept', 'follow', 'poke', 'subscribe_user', 'subscribe_profile', 'gift'};
const _commentActions = {'comment', 'reply'};
const _commentNodes = {'post_comment', 'post_reply'};

bool _numeric(String s) => RegExp(r'^\d+$').hasMatch(s);

NotificationTarget resolveNotificationTarget(Map n) {
  final action = (n['action'] ?? '').toString();
  final nodeType = (n['node_type'] ?? '').toString();
  final nodeUrl = (n['node_url'] ?? '').toString();

  if (action == 'react_story' || nodeType == 'story') {
    final id = (n['story_id'] ?? nodeUrl).toString();
    return _numeric(id) ? NotificationTarget(NotifTarget.story, id) : NotificationTarget.none;
  }
  final conv = (n['conversation_id'] ?? '').toString();
  if (_numeric(conv)) return NotificationTarget(NotifTarget.conversation, conv);

  List<String> seg = const [];
  try {
    seg = Uri.parse((n['url'] ?? '').toString()).pathSegments.where((s) => s.isNotEmpty).toList();
  } catch (_) {}
  if (seg.isEmpty) return NotificationTarget.none;

  switch (seg[0]) {
    case 'posts':
      if (seg.length >= 2 && _numeric(seg[1])) {
        final nid = Uri.parse((n['url'] ?? '').toString()).queryParameters['notify_id'] ?? '';
        final cid = nid.startsWith('comment_') && _numeric(nid.substring(8)) ? nid.substring(8) : '';
        return NotificationTarget(NotifTarget.post, seg[1], '', _commentActions.contains(action) || _commentNodes.contains(nodeType), cid);
      }
      return NotificationTarget.none;
    case 'messages':
      return seg.length >= 2 && _numeric(seg[1]) ? NotificationTarget(NotifTarget.conversation, seg[1]) : NotificationTarget.none;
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
      // photos and admin pages have no native screen.
      if (seg.length == 1 && _profileActions.contains(action) && !_numeric(seg[0])) {
        return NotificationTarget(NotifTarget.profile, seg[0]);
      }
      return NotificationTarget.none;
  }
}
