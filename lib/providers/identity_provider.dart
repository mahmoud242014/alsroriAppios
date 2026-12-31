import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../utilities/functions.dart' show getSharedPref, setSharedPref, removeSharedPref;
import '../utilities/managed_pages.dart';

/// The identity the app is speaking as: the person, or one of the pages they administer.
///
/// It is stored, not held in a screen. The app used to offer a page in a composer and forget it the
/// moment the screen closed, so a message written as a page left the next one written as the person
/// without a word. One value, one place, read by every surface that draws or sends an identity.
class IdentityNotifier extends Notifier<ManagedPage?> {
  /// The page as it was last seen: id, name and picture are enough to draw the app before any
  /// network answer, and the list the site returns replaces it when it is read.
  static const String storageKey = 'active-page';

  @override
  ManagedPage? build() {
    _restore();
    return null;
  }

  Future<void> _restore() async {
    try {
      final raw = await getSharedPref(storageKey);
      if (raw == null || raw.trim().isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      final id = '${decoded['id'] ?? ''}'.trim();
      if (id.isEmpty) return;
      state = ManagedPage(
        id: id,
        name: '${decoded['name'] ?? ''}',
        picture: '${decoded['picture'] ?? ''}',
      );
    } catch (_) {
      /* an unreadable value is no page, never a half page */
    }
  }

  /// Speak as [page] from now on, or as the person when it is null.
  Future<void> use(ManagedPage? page) async {
    state = page;
    if (page == null) {
      await clear();
      return;
    }
    try {
      await setSharedPref(
          storageKey, jsonEncode({'id': page.id, 'name': page.name, 'picture': page.picture}));
    } catch (_) {/* the switch still holds for this run */}
  }

  /// Back to the person: the stored page goes with the value, so a restart cannot restore it.
  Future<void> clear() async {
    state = null;
    try {
      await removeSharedPref(storageKey);
    } catch (_) {}
  }
}

final activeIdentityProvider =
    NotifierProvider<IdentityNotifier, ManagedPage?>(IdentityNotifier.new);
