/// A username suggestion built from the person's own name.
///
/// It is only ever a suggestion: the field stays editable, and the moment the person
/// types their own name the app stops suggesting. The site refuses a username that is
/// already taken, so the candidates are ordered from the plain form to numbered ones and
/// the next one is offered when the site says the name is gone.
library;

import 'dart:math';

/// The name reduced to what a username can hold: lower-case latin letters, digits,
/// dots and underscores. Anything else (spaces, dashes, Arabic letters) is dropped.
String usernamePart(String raw) {
  final lower = raw.toLowerCase().trim();
  final kept = lower.replaceAll(RegExp(r'[^a-z0-9_.]'), '');
  return kept.replaceAll(RegExp(r'^[_.]+|[_.]+$'), '');
}

/// The plain form: first name and last name joined, or whichever one was given.
String usernameBase(String first, String last) {
  final a = usernamePart(first);
  final b = usernamePart(last);
  final joined = '$a$b';
  if (joined.length >= 3) return joined;
  /* a name with no latin letters at all, which is common here: a neutral start */
  return 'user${1000 + Random().nextInt(9000)}';
}

/// The names to try, in order: the plain form, then numbered ones, then the plain form
/// with a few digits, which is what the site itself falls back to.
List<String> usernameCandidates(String first, String last, {int numbered = 3, int seed = 0}) {
  final base = usernameBase(first, last);
  final out = <String>[base];
  for (var i = 1; i <= numbered; i++) {
    out.add('$base$i');
  }
  final digits = seed == 0 ? Random().nextInt(90) + 10 : seed;
  out.add('$base$digits');
  return out;
}

/// The candidate to offer after [tried] was refused, or null when the list is used up.
String? nextUsernameCandidate(List<String> candidates, String tried) {
  final at = candidates.indexOf(tried);
  if (at < 0) return candidates.isEmpty ? null : candidates.first;
  return at + 1 < candidates.length ? candidates[at + 1] : null;
}

/// Whether the site's answer is telling us the username is already gone.
bool usernameTakenMessage(String? message) {
  if (message == null) return false;
  final m = message.toLowerCase();
  final aboutName = m.contains('username') || m.contains('user name') || message.contains('المستخدم') || message.contains('اسم');
  if (!aboutName) return false;
  return m.contains('taken') ||
      m.contains('exist') ||
      m.contains('already') ||
      m.contains('used') ||
      m.contains('unavailable') ||
      message.contains('مستخدم') ||
      message.contains('محجوز') ||
      message.contains('غير متاح');
}
