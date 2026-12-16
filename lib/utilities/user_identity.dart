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
  final name = _s(user['user_name']);
  return looksGenerated(name) ? fallback : (name.isEmpty ? fallback : name);
}

/// A generated identifier is a run of lower-case letters and digits with nothing word-like in it.
/// Kept deliberately narrow: an ordinary handle someone chose must still be shown.
bool looksGenerated(String handle) {
  if (handle.isEmpty) return false;
  if (!RegExp(r'^[a-z0-9._]+$').hasMatch(handle)) return false;
  if (RegExp(r'[._]').hasMatch(handle)) return false;
  return RegExp(r'^[a-z]{6,}$').hasMatch(handle) ||
      RegExp(r'^[a-z0-9]{8,}$').hasMatch(handle);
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

/// The query value for a profile lookup: the id when the payload carries one, else the identifier.
/// The site accepts both; the id survives a handle change.
Map<String, String> profileLookup(Map? user) {
  final id = _s(user?['user_id']);
  if (id.isNotEmpty) return {'user_id': id};
  final name = _s(user?['user_name']);
  return name.isEmpty ? const {} : {'username': name};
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
