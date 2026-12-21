/// Who is online: the site's own `user_is_online` field, read rather than worked out here.
///
/// The field is on every row of GET /chat/conversations and on every message in GET /chat/messages,
/// carrying that sender's value, so the list, the chat header and the site all read the same answer
/// instead of two of them deriving it and drifting apart.
///
/// The flag is read, not overruled, but it is not taken on trust alone: 0 is offline, and 1 is
/// online only when the row also says the account is active. A closed account reading as online is
/// the bug that was reported, and until the site enforces that rule inside its own user_online(),
/// the app keeps its own check. When the site's fix lands both conditions agree and the check costs
/// nothing.
///
/// Payloads that carry no such field - a contact, a blocked user, a reaction, a call row - fall back
/// to the last-activity rule: inside [onlineWindow], account active, and the last seen usable. That
/// fallback is all those screens have, and it stays only for them.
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

/// Online, from the site's flag when the payload has it, otherwise from the last activity.
bool isOnlineNow(Map user, {DateTime? now}) {
  if (accountIsClosed(user)) return false;
  /* the site's field decides when it is there: 0 is offline, 1 is online, and neither needs the
     last seen to agree */
  final flag = user['user_is_online'];
  if (flag != null && flag.toString().trim().isNotEmpty) return _flagTrue(flag);
  final seen = parseLastSeen(user['user_last_seen']);
  if (seen == null) return false;
  final at = now ?? DateTime.now();
  final age = at.difference(seen);
  if (age > onlineWindow) return false;
  if (age < -presenceSkew) return false; // a last seen far in the future is not evidence
  return true;
}
