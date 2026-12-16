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
/// The site's own precedence is username first, so that is what the app sends and all it sends. A
/// second parameter that the server may or may not read is not a fallback; it is a second way for
/// the same request to be wrong.
Map<String, String> profileLookup(Map? user) {
  final name = _s(user?['user_name']);
  return name.isEmpty ? const {} : {'username': name};
}

/// Whether the handle request screens exist in this build. Off unless the build turns it on.
const bool handlesEnabled = bool.fromEnvironment('ALSRORI_HANDLES', defaultValue: false);

/// The member's handle state, as the site's user/handle read returns it.
///
/// The contract: verified, handle_approved, handle, display_name, and either no pending request or
/// a pending object with `requested` and `time`. After a rejection the pending object is gone and a
/// member may ask again; while a new request is under review an already approved handle stays
/// visible, so the two are read separately and never overwrite each other.
class HandleState {
  const HandleState({
    this.verified = false,
    this.handleApproved = false,
    this.handle,
    this.displayName = '',
    this.pendingHandle,
    this.pendingTime,
  });

  final bool verified;
  final bool handleApproved;
  final String? handle;
  final String displayName;
  final String? pendingHandle;
  final String? pendingTime;

  bool get hasPending => pendingHandle != null && pendingHandle!.isNotEmpty;

  /// What to draw as the member's public handle: the approved one, even while a new request is
  /// under review, and never a pending one that has not been approved.
  String? get visibleHandle => handleApproved ? handle : null;

  /// A request can be made by a verified member with nothing under review. A rejection clears the
  /// pending object server-side, which is what re-opens this.
  bool get canRequest => verified && !hasPending;

  static HandleState parse(Map? data) {
    if (data == null) return const HandleState();
    bool flag(dynamic v) => v == true || '${v ?? ''}'.trim() == '1' || '${v ?? ''}'.trim().toLowerCase() == 'true';
    String text(dynamic v) => v == null ? '' : '$v'.trim();
    final pending = data['pending'];
    final pendingMap = pending is Map ? pending : const {};
    final pendingHandle = text(pendingMap['requested'] ?? data['pending_handle']);
    final pendingTime = text(pendingMap['time'] ?? data['pending_time']);
    final handle = text(data['handle'] ?? data['user_handle']);
    return HandleState(
      verified: flag(data['verified']),
      handleApproved: flag(data['handle_approved']),
      handle: handle.isEmpty ? null : handle,
      displayName: text(data['display_name'] ?? data['user_fullname']),
      pendingHandle: pendingHandle.isEmpty ? null : pendingHandle,
      pendingTime: pendingTime.isEmpty ? null : pendingTime,
    );
  }
}
