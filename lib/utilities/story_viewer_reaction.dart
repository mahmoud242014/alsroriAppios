import 'functions.dart' show decodeHtmlEntities;

/// The reaction a viewer left on a story, as the site reports it in `feed/story/viewers`.
///
/// The row carries `has_reaction`, and `reaction_key` (one of the site's seven names) plus
/// `reaction_emoji`. When there is no reaction those keys are still present but empty, so the
/// flag is what decides; reading the strings alone would treat "present but empty" as a reaction.
class StoryViewerReaction {
  /// The site's reaction name, for the app's own reaction art. Empty when there is none.
  final String key;

  /// The emoji the site sent for it, shown when the name is not one the app draws.
  final String emoji;

  const StoryViewerReaction(this.key, this.emoji);

  static const none = StoryViewerReaction('', '');

  bool get isEmpty => key.isEmpty && emoji.isEmpty;
  bool get isNotEmpty => !isEmpty;
}

bool _flag(dynamic v) {
  if (v == true) return true;
  if (v is num) return v != 0;
  final s = (v ?? '').toString().trim().toLowerCase();
  return s == '1' || s == 'true' || s == 'yes';
}

/// The reaction on one viewer row, or [StoryViewerReaction.none].
StoryViewerReaction storyViewerReaction(dynamic row) {
  if (row is! Map) return StoryViewerReaction.none;
  if (!_flag(row['has_reaction'])) return StoryViewerReaction.none;
  /* The site can hand either field over HTML-encoded (`&hearts;`, `&#10084;`), and the viewers
     sheet draws them as text, so an undecoded entity would reach the screen as those characters
     instead of the heart. Decode at the edge, once, so every reader gets the real character. */
  final key = decodeHtmlEntities((row['reaction_key'] ?? '').toString()).trim();
  final emoji = decodeHtmlEntities((row['reaction_emoji'] ?? '').toString()).trim();
  if (key.isEmpty && emoji.isEmpty) return StoryViewerReaction.none;
  return StoryViewerReaction(key, emoji);
}
