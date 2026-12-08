/// The reaction a viewer left on a story, as the site names it.
///
/// The viewers route answers one row per person. Which key carries their reaction has differed
/// between answers, and a row without one must simply show nothing, so every shape the site has
/// used is read here instead of at the widget.
String storyViewerReaction(dynamic row) {
  if (row is! Map) return '';
  for (final k in const ['reaction', 'reaction_type', 'react', 'reaction_emoji', 'emoji']) {
    final v = row[k];
    if (v is String && v.trim().isNotEmpty) return v.trim();
    if (v is Map) {
      for (final kk in const ['emoji', 'name', 'type', 'reaction']) {
        final s = (v[kk] ?? '').toString().trim();
        if (s.isNotEmpty) return s;
      }
    }
  }
  return '';
}
