/// Who a person is versus what they are called.
///
/// The site keeps three separate things: `user_name` is the stable identifier that login, profile
/// lookup, links and mentions all use; `user_fullname` is the label a person reads; and
/// `user_handle` with `handle_approved` is an optional public alias a verified member asked for.
/// New accounts get a generated `user_name`, so it must never be shown as a label - it is an
/// identifier, not a name.
library;

String _s(dynamic v) => v == null ? '' : '$v'.trim();

/// The label to draw for a person: their full name, then the name parts, and only as a last
/// resort an identifier that does not look generated.
String displayNameOf(Map? user, {String fallback = ''}) {
  if (user == null) return fallback;
  final full = _s(user['user_fullname']);
  if (full.isNotEmpty) return full;
  final first = _s(user['user_firstname']).isNotEmpty
      ? _s(user['user_firstname'])
      : _s(user['first_name']);
  final last = _s(user['user_lastname']).isNotEmpty
      ? _s(user['user_lastname'])
      : _s(user['last_name']);
  final parts = [first, last].where((p) => p.isNotEmpty).join(' ');
  if (parts.isNotEmpty) return parts;
  /* Never guess from the letters: a legacy account can look exactly like a generated one, and
     hiding a real handle would be worse than showing an odd one. Only an explicit marker from the
     server, or the absence of any name, sends us to the neutral fallback. */
  if (identifierIsGenerated(user)) return fallback;
  final name = _s(user['user_name']);
  return name.isEmpty ? fallback : name;
}

/// True only when the payload says so. Any of these markers counts; nothing is inferred.
bool identifierIsGenerated(Map? user) {
  if (user == null) return false;
  for (final key in const ['user_name_generated', 'is_generated_username', 'generated_username', 'username_generated']) {
    final v = user[key];
    if (v == true || '${v ?? ''}'.trim() == '1' || '${v ?? ''}'.trim().toLowerCase() == 'true') return true;
  }
  return false;
}

/// The approved public alias, or null when there is none. Never falls back to the identifier.
String? publicHandleOf(Map? user) {
  if (user == null) return null;
  final approved = user['handle_approved'];
  final isApproved = approved == true || '$approved'.trim() == '1' || '$approved'.trim().toLowerCase() == 'true';
  if (!isApproved) return null;
  final handle = _s(user['user_handle']);
  return handle.isEmpty ? null : handle;
}

/// What to draw where a handle belongs, or null when the person has no approved alias. This is the
/// only place the app should produce an '@' line, so a generated identifier can never leak into one.
String? atHandleOf(Map? user) {
  final handle = publicHandleOf(user);
  return handle == null ? null : '@$handle';
}

/// The query for a profile lookup.
///
/// The deployed server reads `username`; the staged one also reads `user_id`. Both are sent when
/// the payload has them, so the same call works against either server and the id survives a handle
/// change once the newer server is live.
Map<String, String> profileLookup(Map? user) {
  final out = <String, String>{};
  final name = _s(user?['user_name']);
  if (name.isNotEmpty) out['username'] = name;
  final id = _s(user?['user_id']);
  if (id.isNotEmpty) out['user_id'] = id;
  return out;
}

/// The member's handle state, as the site's user/handle read returns it.
class HandleState {
  const HandleState({
    required this.eligible,
    this.current,
    this.displayName = '',
    this.pendingHandle,
    this.pendingStatus = '',
  });

  final bool eligible;
  final String? current;
  final String displayName;
  final String? pendingHandle;
  final String pendingStatus;

  bool get hasPending => pendingHandle != null && pendingHandle!.isNotEmpty;

  static HandleState parse(Map? data) {
    if (data == null) return const HandleState(eligible: false);
    final eligible = data['eligible'] == true || '${data['eligible']}' == '1';
    final current = _s(data['user_handle'] ?? data['handle']);
    final pending = _s(data['pending_handle'] ?? (data['pending'] is Map ? data['pending']['handle'] : ''));
    final status = _s(data['pending_status'] ?? (data['pending'] is Map ? data['pending']['status'] : ''));
    return HandleState(
      eligible: eligible,
      current: current.isEmpty ? null : current,
      displayName: _s(data['user_fullname']),
      pendingHandle: pending.isEmpty ? null : pending,
      pendingStatus: status,
    );
  }
}
