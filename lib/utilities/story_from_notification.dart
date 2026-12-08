import 'story_highlights.dart';

/// Where a story reaction notification leads: the tray when the story is still live, otherwise
/// the highlight that holds it.
///
/// The site notifies a reaction with the story's id, but a highlight is not in the 24 hour tray,
/// so looking only there ended in "no longer available" for exactly the notifications that said
/// someone reacted. A highlight keeps its stories after they expire, so the notification can
/// still open the right one.
class StoryFromNotification {
  /// One viewer group, shaped the way the story viewer reads it, and the index of the story the
  /// notification named inside it.
  final Map<String, dynamic> group;
  final int index;
  const StoryFromNotification(this.group, this.index);
}

bool _numeric(String s) => RegExp(r'^\d+$').hasMatch(s);

/// The story's owner, from the notification's `to_user_id`. Empty when the payload does not say.
String storyNotificationOwner(Map n) {
  final v = (n['to_user_id'] ?? '').toString().trim();
  return _numeric(v) ? v : '';
}

/// The story the notification names: `node_url` carries the story id as a string.
String storyNotificationStoryId(Map n) {
  final v = (n['story_id'] ?? n['node_url'] ?? '').toString().trim();
  return _numeric(v) ? v : '';
}

/// The media the notification names: `notify_id` carries the media id.
String storyNotificationMediaId(Map n) {
  final v = (n['notify_id'] ?? '').toString().trim();
  return _numeric(v) ? v : '';
}

/// The highlight holding the story, read from that person's highlights.
///
/// The payload has no highlight id, so the only way to the right highlight is to read the
/// owner's highlights and find the one whose stories contain the story id, or the media id when
/// the payload carried only that. Reads only: routes the profile already uses. Null means no
/// highlight could be read, and the caller keeps its own message.
Future<StoryFromNotification?> highlightForStory({
  required String storyId,
  String mediaId = '',
  required String ownerId,
  StoryHighlightsClient? client,
}) async {
  if (!_numeric(storyId) && !_numeric(mediaId)) return null;
  if (!_numeric(ownerId)) return null;
  final api = client ?? StoryHighlightsClient();

  List<StoryHighlight> list;
  try {
    list = await api.forUser(ownerId);
  } catch (_) {
    return null;
  }

  for (final h in list.take(24)) {
    var full = h;
    if (!_holds(h, storyId, mediaId)) {
      /* the list answer does not always carry a highlight's stories */
      try {
        full = await api.one(h.id);
      } catch (_) {
        continue;
      }
    }
    if (_holds(full, storyId, mediaId)) return _group(full, storyId, mediaId);
  }
  return null;
}

bool _isStory(HighlightStory s, String storyId, String mediaId) {
  if (_numeric(storyId) && s.storyId.toString() == storyId) return true;
  return _numeric(mediaId) && s.mediaId.toString() == mediaId;
}

bool _holds(StoryHighlight h, String storyId, String mediaId) =>
    h.stories.any((s) => _isStory(s, storyId, mediaId));

StoryFromNotification? _group(StoryHighlight h, String storyId, String mediaId) {
  final items = [
    for (final s in h.stories)
      {
        'type': s.isPhoto ? 'photo' : 'video',
        'src': s.source,
        'linkText': s.text,
        'media_id': s.mediaId,
        'story_id': s.storyId,
        'time': s.time,
      }
  ];
  if (items.isEmpty) return null;
  final at = h.stories.indexWhere((s) => _isStory(s, storyId, mediaId));
  return StoryFromNotification({
    'name': h.title,
    'photo': h.cover,
    'is_me': false,
    'story_id': 0,
    'highlight_id': h.id,
    /* the viewer opens this story first, so the tap lands on the one reacted to */
    'start_index': at < 0 ? 0 : at,
    'items': items,
  }, at < 0 ? 0 : at);
}
