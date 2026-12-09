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

/// The id a notification field carries. The site says node_url holds the story id as a string,
/// but a field with that name can also arrive as a path ("story/123", or a full link), so a value
/// that is not a bare number is reduced to the trailing digits of its last segment. Empty when
/// there is no number to take.
String _idOf(dynamic raw) {
  final s = (raw ?? '').toString().trim();
  if (s.isEmpty) return '';
  if (_numeric(s)) return s;
  final segs = s.split(RegExp(r'[/?&=#]')).where((e) => e.isNotEmpty);
  for (final seg in segs.toList().reversed) {
    final m = RegExp(r'(\d+)$').firstMatch(seg);
    if (m != null) return m.group(1)!;
  }
  return '';
}

/// The story's owner, from the notification's `to_user_id`. Empty when the payload does not say.
String storyNotificationOwner(Map n) => _idOf(n['to_user_id']);

/// The story the notification names: `node_url` carries the story id as a string.
String storyNotificationStoryId(Map n) => _idOf(n['story_id'] ?? n['node_url']);

/// The media the notification names: `notify_id` carries the media id.
String storyNotificationMediaId(Map n) => _idOf(n['notify_id']);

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

  /* every highlight, not the first page of them: a story can sit in the oldest one, and the list
     route answers them all in one call. The per-highlight read below only happens for the ones
     whose list entry does not carry their stories. */
  for (final h in list) {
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
