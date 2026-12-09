import 'package:shared_preferences/shared_preferences.dart';

/// Post ids this device published that the site is still converting.
///
/// The site hides a converting post everywhere, its author included: listings leave it out, and
/// `feed/post?id=` answers 404 exactly as it does for a deleted or hidden post. The id of a post
/// this device just published is the only thing that tells "mine, still converting" apart from
/// "gone", so it is remembered here until `feed/post` hands the post back ready, or the site's
/// `video_converted` notification names it.
///
/// Kept in memory for the session and mirrored to shared preferences, so a post that finishes
/// converting while the app is closed is still recognised as ours when it is opened.
class ConvertingPosts {
  ConvertingPosts._();

  static const _key = 'converting_post_ids';

  static final Set<String> _ids = <String>{};

  /// The ids being waited on. Read-only view for tests and screens.
  static Set<String> get ids => Set.unmodifiable(_ids);

  static bool contains(String? id) => id != null && id.isNotEmpty && _ids.contains(id);

  /// Reads the ids saved by an earlier run. Safe to call more than once.
  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _ids
        ..clear()
        ..addAll(prefs.getStringList(_key) ?? const <String>[]);
    } catch (_) {
      /* no storage on this platform: the in-memory set still works for this session */
    }
  }

  /// Remembers a post the site accepted but is still converting. An id that is already known, or
  /// missing entirely (an answer without one), changes nothing.
  static Future<void> add(String? id) async {
    if (id == null || id.isEmpty || !_ids.add(id)) return;
    await _save();
  }

  /// Forgets a post that is ready, was deleted, or was named by the site as converted.
  static Future<void> remove(String? id) async {
    if (id == null || !_ids.remove(id)) return;
    await _save();
  }

  static Future<void> clear() async {
    _ids.clear();
    await _save();
  }

  static Future<void> _save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_key, _ids.toList());
    } catch (_) {
      /* the session keeps working; only the restart-survival is lost */
    }
  }
}
