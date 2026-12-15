/// Where the key of an unsettled gift attempt is remembered.
///
/// A gift whose answer never arrived, or which the site says is still in flight, must keep its
/// `event_id` even if the sheet is closed and opened again: a new key would be a second charge for
/// the same tap. So the key is written down before the request, survives dismissal and
/// re-authentication, and is released only on a success or on one of the site's typed pre-debit
/// denials.
///
/// What is stored: the client's own idempotency token, under a slot built from the account, the
/// scope and the gift. What is never stored: the wallet PIN, the session token, any credential, any
/// amount, any balance. The account part of the slot is a one-way fingerprint of the account id, so
/// a different account cannot see this one's attempts, while the same account finds its own again
/// after signing in afresh.
///
/// Every method here reports a storage failure instead of hiding it: a paid send must not go out
/// when the key that makes its retry safe cannot be written.
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'accounts.dart' show activeAccount;

/// One slot: the account fingerprint, the scope (`live:<post>` or `call:<id>`), and the gift.
String giftAttemptSlot({
  required String account,
  required String scope,
  required String giftId,
}) =>
    '$account|$scope|$giftId';

/// A one-way marker for the account. The session token is not part of it: an attempt that is still
/// unresolved has to be found again after the same person signs in again.
String accountFingerprint(String userId) => sha256
    .convert(utf8.encode('alsrori-gift-account|$userId'))
    .toString()
    .substring(0, 32);

/// The fingerprint for whoever is signed in now, resolved at send time rather than at build time.
/// An empty string means nobody is signed in, which is a reason not to send a paid gift at all.
Future<String> Function() giftAttemptAccountMarker = () async {
  final account = await activeAccount();
  if (account == null) return '';
  return accountFingerprint('${account.userId}');
};

/// Thrown when the store cannot be read or written. A caller must treat this as "do not send".
class GiftAttemptStorageFailure implements Exception {
  const GiftAttemptStorageFailure();
  @override
  String toString() => 'GiftAttemptStorageFailure';
}

abstract class GiftAttemptStore {
  /// Every unresolved attempt for this account and scope: gift id to the key it is holding.
  /// Throws [GiftAttemptStorageFailure] when it cannot be read.
  Future<Map<String, String>> unresolved(String account, String scope);

  /// Writes the key for this slot. Returns false when a different key already holds it.
  /// Throws [GiftAttemptStorageFailure] when it cannot be written.
  Future<bool> remember(String slot, String eventId);

  /// Releases the slot. Throws [GiftAttemptStorageFailure] when it cannot be written.
  Future<void> forget(String slot);
}

const String kGiftAttemptsKey = 'gift_attempts';

class PrefsGiftAttemptStore implements GiftAttemptStore {
  @override
  Future<Map<String, String>> unresolved(String account, String scope) async {
    final map = await _read();
    final prefix = '$account|$scope|';
    final out = <String, String>{};
    map.forEach((slot, value) {
      if (!slot.startsWith(prefix)) return;
      if (value is! String || value.isEmpty) return;
      out[slot.substring(prefix.length)] = value;
    });
    return out;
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
      throw const GiftAttemptStorageFailure();
    }
  }

  Future<void> _write(Map<String, dynamic> map) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final ok = await prefs.setString(kGiftAttemptsKey, jsonEncode(map));
      if (!ok) throw const GiftAttemptStorageFailure();
    } catch (_) {
      throw const GiftAttemptStorageFailure();
    }
  }
}

/// A store that keeps nothing across a restart: for tests, and for a build with no storage.
class MemoryGiftAttemptStore implements GiftAttemptStore {
  final Map<String, String> held = <String, String>{};

  /// Set to make the store behave like a device whose storage is unavailable.
  bool broken = false;

  @override
  Future<Map<String, String>> unresolved(String account, String scope) async {
    if (broken) throw const GiftAttemptStorageFailure();
    final prefix = '$account|$scope|';
    final out = <String, String>{};
    held.forEach((slot, value) {
      if (slot.startsWith(prefix)) out[slot.substring(prefix.length)] = value;
    });
    return out;
  }

  @override
  Future<bool> remember(String slot, String eventId) async {
    if (broken) throw const GiftAttemptStorageFailure();
    if (eventId.isEmpty) return true;
    final current = held[slot];
    if (current != null && current.isNotEmpty && current != eventId) {
      return false;
    }
    held[slot] = eventId;
    return true;
  }

  @override
  Future<void> forget(String slot) async {
    if (broken) throw const GiftAttemptStorageFailure();
    held.remove(slot);
  }
}

/// The store the gift sheet uses unless a caller hands it another one.
GiftAttemptStore giftAttemptStore = PrefsGiftAttemptStore();
