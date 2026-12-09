/// The reaction types a chat message can carry, in the site's own order.
///
/// The same set the feed uses. The site's `reactions_enabled` map decides which
/// of them are offered; when that map is missing from the settings payload the
/// whole set is offered rather than nothing, because a picker with no faces
/// reads as "chat has no reactions".
const kChatReactionTypes = <String>[
  'like',
  'love',
  'haha',
  'yay',
  'wow',
  'sad',
  'angry',
];

/// The types to offer on a message: the site's enabled map when it has entries,
/// in the standard order with anything unusual kept at the end, otherwise the
/// standard set.
List<String> chatReactionTypes(dynamic enabled) {
  if (enabled is Map && enabled.isNotEmpty) {
    final known = [
      for (final t in kChatReactionTypes)
        if (enabled.containsKey(t)) t
    ];
    final extra = [
      for (final k in enabled.keys)
        if (!kChatReactionTypes.contains('$k')) '$k'
    ];
    final all = [...known, ...extra];
    if (all.isNotEmpty) return all;
  }
  return List<String>.from(kChatReactionTypes);
}

/// How many of one type a message carries: the map the site sends, or the count
/// column when the map is missing. A type the payload never counted is zero,
/// never a throw.
int chatReactionCount(Map message, String type) {
  final map = message['reactions'];
  final fromMap = map is Map ? map[type] : null;
  final raw = fromMap ?? message['reaction_${type}_count'];
  return int.tryParse('${raw ?? 0}') ?? 0;
}

/// The message after a reaction the site confirmed.
///
/// Pure and total: every type is read through [chatReactionCount], so a type
/// the payload has no column for still updates cleanly instead of throwing in
/// the middle of the write. Tapping the reaction you already have removes it;
/// any other tap replaces your previous one, which is the site's own rule.
Map<String, dynamic> applyChatReaction(Map<String, dynamic> message, String type) {
  final out = Map<String, dynamic>.from(message);
  final counts = <String, int>{
    for (final t in kChatReactionTypes) t: chatReactionCount(message, t),
  };
  final previous = (message['i_react'] == true && message['i_reaction'] is String)
      ? message['i_reaction'] as String
      : null;
  final total = int.tryParse('${message['reactions_total_count'] ?? 0}') ?? 0;
  var newTotal = total;
  String? mine;

  if (previous == type) {
    /* the same reaction again: removed */
    counts[type] = (counts[type] ?? 0) > 0 ? counts[type]! - 1 : 0;
    newTotal = total > 0 ? total - 1 : 0;
    mine = null;
  } else {
    if (previous != null) {
      counts[previous] =
          (counts[previous] ?? 0) > 0 ? counts[previous]! - 1 : 0;
    }
    counts[type] = (counts[type] ?? 0) + 1;
    if (previous == null) newTotal = total + 1;
    mine = type;
  }

  out['reactions_total_count'] = newTotal;
  out['reactions'] = {for (final e in counts.entries) e.key: '${e.value}'};
  for (final t in kChatReactionTypes) {
    out['reaction_${t}_count'] = '${counts[t] ?? 0}';
  }
  out['i_reaction'] = mine;
  out['i_react'] = mine != null;
  return out;
}
