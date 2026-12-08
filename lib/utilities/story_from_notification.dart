import 'story_highlights.dart';

/// Where a story notification leads: the tray when the story is still live, otherwise the
/// highlight that holds it.
///
/// The site notifies a reaction to a highlight with the story's id, but a highlight is not in the
/// 24 hour tray, so looking only there ended in "no longer available" for exactly the
/// notifications that said someone reacted. A highlight keeps its stories after they expire, so
/// the notification can still open the right one.
class StoryFromNotification {
  /// One viewer group, shaped the way the story viewer reads it, and the index of the story the
  /// notification named inside it.
  final Map<String, dynamic> group;
  final int index;
  const StoryFromNotification(this.group, this.index);
}

/// The keys the site's notification payload has used for the person it is about.
const List<String> storyNotificationOwnerKeys = [
  'user_id',
  'notifier_id',
  'sender_id',
  'from_id',
  'story_user_id',
];

/// The person a story notification is about, or an empty string when the payload does not say.
String storyNotificationOwner(Map n) {
  for (final k in storyNotificationOwnerKeys) {
    final v = (n[k] ?? '').toString();
    if (RegExp(r'^\d+$').hasMatch(v)) return v;
  }
  return '';
}

/// The highlight holding [storyId], for [ownerId] when the payload named them, or the highlight
/// itself when the notification named one. Null means no highlight could be read.
///
/// Reads only: two site routes, both of which the profile already uses.
Future<StoryFromNotification?> highlightForStory({
  required String storyId,
  required String ownerId,
  StoryHighlightsClient? client,
}) async {
  if (storyId.isEmpty) return null;
  final api = client ?? StoryHighlightsClient();

  /// A highlight's stories are not always carried in the list answer, so a highlight that could
  /// hold the story is read once.
  Future<StoryFromNotification?> fromHighlight(StoryHighlight h) async {
    var full = h;
    if (!_holds(h, storyId)) {
      try {
        full = await api.one(h.id);
      } catch (_) {
        return null;
      }
    }
    return _holds(full, storyId) ? _group(full, storyId) : null;
  }

  if (ownerId.isNotEmpty) {
    List<StoryHighlight> list;
    try {
      list = await api.forUser(ownerId);
    } catch (_) {
      list = const [];
    }
    for (final h in list.take(24)) {
      final found = await fromHighlight(h);
      if (found != null) return found;
    }
  }

  /// Some payloads put the highlight's own id where the story id goes; one read settles it.
  if (RegExp(r'^\d+$').hasMatch(storyId)) {
    try {
      final direct = await api.one(int.parse(storyId));
      /* only when the id named the highlight itself; a highlight that merely exists is not it */
      if (direct.id.toString() == storyId) return _group(direct, storyId);
    } catch (_) {
      return null;
    }
  }
  return null;
}

bool _holds(StoryHighlight h, String storyId) => h.stories.any((s) => _isStory(s, storyId));

bool _isStory(HighlightStory s, String storyId) =>
    s.storyId.toString() == storyId || s.mediaId.toString() == storyId;

StoryFromNotification? _group(StoryHighlight h, String storyId) {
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
  final at = h.stories.indexWhere((s) => _isStory(s, storyId));
  return StoryFromNotification({
    'name': h.title,
    'photo': h.cover,
    'is_me': false,
    'story_id': 0,
    'highlight_id': h.id,
    'items': items,
  }, at < 0 ? 0 : at);
}
