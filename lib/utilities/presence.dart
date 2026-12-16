/// Who is online, decided here rather than taken from the server's `user_is_online` flag.
///
/// The site's flag comes back set for accounts that are closed or were active days ago, so the
/// app cannot trust it on its own. The rule the app follows: an account is online only while its
/// last activity is inside [onlineWindow] and the account is active. A closed or deactivated
/// account is never online, however fresh its last activity. Everything else shows the real
/// last seen, in Arabic, and nothing at all when the server sent no last seen.
library;

/// How long after its last activity an account still counts as online.
///
/// Settled with the site at 300 seconds, the same window the live studio's sweep uses, so the app
/// and the site agree to the second. This is fixed, not a guess: change it only if the site does.
const Duration onlineWindow = Duration(seconds: 300);

/// Clock skew allowed between the device and the server, so a last seen a few seconds in the
/// future does not read as "not online".
const Duration presenceSkew = Duration(minutes: 2);

const Set<String> _closedWords = {
  'closed',
  'deactivated',
  'deleted',
  'inactive',
  'disabled',
  'suspended',
  'banned',
};

bool _flagTrue(dynamic v) {
  if (v == null) return false;
  if (v is bool) return v;
  if (v is int) return v == 1;
  final s = v.toString().trim().toLowerCase();
  return s == '1' || s == 'true' || s == 'yes';
}

bool _flagFalse(dynamic v) {
  if (v == null) return false;
  if (v is bool) return !v;
  if (v is int) return v == 0;
  final s = v.toString().trim().toLowerCase();
  return s == '0' || s == 'false' || s == 'no';
}

/// True when the payload says the account itself is closed, deactivated or deleted. Missing
/// fields are not evidence either way, so an account with no status fields is treated as active.
bool accountIsClosed(Map user) {
  for (final key in const [
    'user_status',
    'user_account_status',
    'user_state',
    'user_account_state',
  ]) {
    final v = user[key];
    if (v == null) continue;
    if (_closedWords.contains(v.toString().trim().toLowerCase())) return true;
  }
  for (final key in const [
    'user_is_closed',
    'user_closed',
    'user_deactivated',
    'user_is_deactivated',
    'user_deleted',
    'user_is_deleted',
    'user_disabled',
    'user_is_disabled',
  ]) {
    if (_flagTrue(user[key])) return true;
  }
  for (final key in const ['user_active', 'user_is_active', 'user_enabled']) {
    if (user.containsKey(key) && _flagFalse(user[key])) return true;
  }
  return false;
}

/// The server's last seen as a local time, or null when it sent nothing usable. The server writes
/// `yyyy-MM-dd HH:mm:ss` in UTC; a value that already carries an offset is honoured as sent.
DateTime? parseLastSeen(dynamic raw) {
  if (raw == null) return null;
  final s = raw.toString().trim();
  if (s.isEmpty || s == 'null' || s == '0') return null;
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})[ T](\d{2}):(\d{2}):(\d{2})$')
      .firstMatch(s);
  if (m == null) {
    final iso = DateTime.tryParse(s);
    return iso?.toLocal();
  }
  final utc = DateTime.utc(
    int.parse(m.group(1)!),
    int.parse(m.group(2)!),
    int.parse(m.group(3)!),
    int.parse(m.group(4)!),
    int.parse(m.group(5)!),
    int.parse(m.group(6)!),
  );
  return utc.toLocal();
}

/// Online only when the account is active and its last activity is inside [onlineWindow]. When the
/// payload also carries the server's own flag, a clear "not online" from it still wins, so a
/// recent last seen left behind by a sign-out does not read as online.
bool isOnlineNow(Map user, {DateTime? now}) {
  if (accountIsClosed(user)) return false;
  final seen = parseLastSeen(user['user_last_seen']);
  if (seen == null) return false;
  final at = now ?? DateTime.now();
  final age = at.difference(seen);
  if (age > onlineWindow) return false;
  if (age < -presenceSkew) return false; // a last seen far in the future is not evidence
  if (user.containsKey('user_is_online') && _flagFalse(user['user_is_online'])) {
    return false;
  }
  return true;
}
