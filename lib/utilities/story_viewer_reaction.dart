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
///
/// The site has answered in more than one shape: the `reaction_key` / `reaction_emoji` pair, and
/// a `reaction` field that is either the name or a map of the two. When `has_reaction` is present
/// it decides, because that is the site stating it; when it is absent, a row that names a
/// reaction is a row that has one. A row that names nothing is none either way.
StoryViewerReaction storyViewerReaction(dynamic row) {
  if (row is! Map) return StoryViewerReaction.none;
  var key = decodeHtmlEntities((row['reaction_key'] ?? '').toString()).trim();
  var emoji = decodeHtmlEntities((row['reaction_emoji'] ?? '').toString()).trim();
  final raw = row['reaction'];
  if (raw is Map) {
    if (key.isEmpty) {
      key = decodeHtmlEntities((raw['key'] ?? raw['name'] ?? raw['reaction_key'] ?? '').toString()).trim();
    }
    if (emoji.isEmpty) {
      emoji = decodeHtmlEntities((raw['emoji'] ?? raw['reaction_emoji'] ?? '').toString()).trim();
    }
  } else if (raw != null) {
    final named = decodeHtmlEntities('$raw').trim();
    if (key.isEmpty && emoji.isEmpty && named.isNotEmpty) key = named;
  }
  final hasFlag = row.containsKey('has_reaction');
  final flagged = hasFlag ? _flag(row['has_reaction']) : null;
  if (flagged == false) return StoryViewerReaction.none;
  if (key.isEmpty && emoji.isEmpty) return StoryViewerReaction.none;
  return StoryViewerReaction(key, emoji);
}
