/// The `story_audio` field the site stores for a story's track.
///
/// One JSON object, exactly as the site reads it: `source` is the path its own upload
/// endpoint returned for this account's pending upload, with the track's title and artist
/// beside it. There is deliberately no music id here: a reel's music id means nothing to a
/// story, which keeps its track in the story's own media envelope.
///
/// Empty values are left out rather than sent as blanks, so the reader falls back to its
/// own line instead of drawing an empty label.
Map<String, dynamic> storyAudioPayload({
  required String source,
  String title = '',
  String artist = '',
  String cover = '',
}) {
  final out = <String, dynamic>{'source': source.trim()};
  if (title.trim().isNotEmpty) out['title'] = title.trim();
  if (artist.trim().isNotEmpty) out['artist'] = artist.trim();
  if (cover.trim().isNotEmpty) out['cover'] = cover.trim();
  return out;
}

/// "Title • Artist", or whichever of the two the editor holds.
String storyAudioLabel(String title, String artist) {
  final t = title.trim();
  final a = artist.trim();
  if (t.isNotEmpty && a.isNotEmpty) return '$t • $a';
  return t.isNotEmpty ? t : a;
}
