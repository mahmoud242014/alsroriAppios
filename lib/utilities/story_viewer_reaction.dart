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

/// Every reaction a viewer row carries, in the order the site lists them.
///
/// A row can hold more than one: `reactions_list` is the site's own array, and `reactions_count`
/// says how many it holds. Older rows only carry the single `reaction_key` / `reaction_emoji`
/// pair, and those still work. An empty or unreadable list falls back to the single pair rather
/// than hiding a reaction the row does carry.
List<StoryViewerReaction> storyViewerReactions(dynamic row) {
  if (row is! Map) return const [];
  final out = <StoryViewerReaction>[];
  final list = row['reactions_list'];
  if (list is List) {
    for (final item in list) {
      if (item is Map) {
        final key = decodeHtmlEntities((item['key'] ?? item['name'] ?? item['reaction_key'] ?? '').toString()).trim();
        final emoji = decodeHtmlEntities((item['emoji'] ?? item['reaction_emoji'] ?? '').toString()).trim();
        if (key.isNotEmpty || emoji.isNotEmpty) out.add(StoryViewerReaction(key, emoji));
      } else {
        final named = decodeHtmlEntities('$item').trim();
        if (named.isNotEmpty) out.add(StoryViewerReaction(named, ''));
      }
    }
  }
  if (out.isEmpty) {
    final one = storyViewerReaction(row);
    if (one.isNotEmpty) out.add(one);
  }
  return out;
}

/// How many reactions the site says the row holds, when it says. Null when it does not.
int? storyViewerReactionCount(dynamic row) {
  if (row is! Map) return null;
  final v = row['reactions_count'];
  if (v is int) return v;
  final parsed = int.tryParse((v ?? '').toString().trim());
  return parsed;
}
