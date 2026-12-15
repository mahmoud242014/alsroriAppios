/// Where the key of an unsettled gift attempt is remembered.
///
/// A gift whose answer never arrived, or which the site says is still in flight, must keep its
/// `event_id` even if the sheet is closed and opened again: a new key would be a second charge for
/// the same tap. So the key is written down before the request, survives dismissal, and is released
/// only on a success or on a refusal the site phrased itself.
///
/// What is stored: the client's own idempotency token, under a marker built from the account, the
/// session and the room or call. What is never stored: the wallet PIN, the session token, any
/// credential, any amount and any balance. The account marker is a one-way fingerprint, so the
/// store cannot be turned back into a session.
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'accounts.dart' show activeAccount;

/// The one place an unresolved key lives for one account, one session and one room or call.
abstract class GiftAttemptStore {
  /// The key already written down for this slot, or an empty string.
  Future<String> pending(String slot);

  /// Writes the key for this slot. Returns false when a different key already holds the slot: an
  /// unresolved attempt is never silently replaced by another one.
  Future<bool> remember(String slot, String eventId);

  /// Releases the slot: only after a success, or a refusal the site said did not debit.
  Future<void> forget(String slot);
}

/// One slot: the account and session marker, the scope (`live:<post>` or `call:<id>`), and the gift.
String giftAttemptSlot({
  required String account,
  required String scope,
  required String giftId,
}) =>
    '$account|$scope|$giftId';

/// A one-way marker for the signed-in account and its session. The credential itself is never kept.
String accountMarker(String userId, String token) => sha256
    .convert(utf8.encode('alsrori-gift-attempt|$userId|$token'))
    .toString()
    .substring(0, 32);

/// The marker for whoever is signed in now, resolved at send time rather than at build time.
Future<String> Function() giftAttemptAccountMarker = () async {
  try {
    final account = await activeAccount();
    if (account == null) return '';
    return accountMarker('${account.userId}', account.token);
  } catch (_) {
    return '';
  }
};

const String kGiftAttemptsKey = 'gift_attempts';

class PrefsGiftAttemptStore implements GiftAttemptStore {
  @override
  Future<String> pending(String slot) async {
    final map = await _read();
    final value = map[slot];
    return value is String ? value : '';
  }

  @override
  Future<bool> remember(String slot, String eventId) async {
    if (eventId.isEmpty) return true;
    final map = await _read();
    final held = map[slot];
    if (held is String && held.isNotEmpty && held != eventId) {
      return false;
    }
    map[slot] = eventId;
    /* a store that cannot write must not block the gift: the attempt still goes out, it just
       cannot be recovered after a restart, which is no worse than keeping nothing at all */
    await _write(map);
    return true;
  }

  @override
  Future<void> forget(String slot) async {
    final map = await _read();
    if (map.remove(slot) == null) return;
    await _write(map);
  }

  Future<Map<String, dynamic>> _read() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(kGiftAttemptsKey);
      if (raw == null || raw.isEmpty) return <String, dynamic>{};
      final map = jsonDecode(raw);
      return map is Map ? Map<String, dynamic>.from(map) : <String, dynamic>{};
    } catch (_) {
      /* storage that is not there must never stop a gift being sent */
      return <String, dynamic>{};
    }
  }

  Future<bool> _write(Map<String, dynamic> map) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.setString(kGiftAttemptsKey, jsonEncode(map));
    } catch (_) {
      return false;
    }
  }
}

/// A store that keeps nothing across a restart: for tests, and for a build with no storage.
class MemoryGiftAttemptStore implements GiftAttemptStore {
  final Map<String, String> held = <String, String>{};

  @override
  Future<String> pending(String slot) async => held[slot] ?? '';

  @override
  Future<bool> remember(String slot, String eventId) async {
    if (eventId.isEmpty) return true;
    final current = held[slot];
    if (current != null && current.isNotEmpty && current != eventId) {
      return false;
    }
    held[slot] = eventId;
    return true;
  }

  @override
  Future<void> forget(String slot) async => held.remove(slot);
}

/// The store the gift sheet uses unless a caller hands it another one.
GiftAttemptStore giftAttemptStore = PrefsGiftAttemptStore();
