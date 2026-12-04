// Values read out of a message or the system payload that used to be parsed inline.
//
// Both used to throw inside the bubble: an unreadable voice-note cap was a FormatException, and a
// reaction count sent as a number was an int.parse on an int. A chat message must always render.

/// The site's voice note cap, in seconds. Missing or unreadable falls back to five minutes, which
/// is the cap the player widget documents; zero would make the player divide by zero.
int voiceNotesMaxSeconds(Map<String, dynamic> system) {
  final raw = system['voice_notes_durtaion'];
  final parsed = raw is int ? raw : int.tryParse('$raw');
  return (parsed == null || parsed <= 0) ? 300 : parsed;
}

/// A reaction count can arrive as a string or a number; anything unreadable counts as zero.
int reactionCountOf(dynamic value) {
  if (value is int) return value;
  return int.tryParse('$value') ?? 0;
}
