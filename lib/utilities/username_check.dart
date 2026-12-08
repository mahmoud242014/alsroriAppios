/// The site's own username availability check.
///
/// The website side exposes it at alsrori-username-check.php: no auth, no key, JSON back,
/// and it runs the site's own valid_username, reserved_username and check_username, so a
/// name it calls free also passes signup validation. Only `"available": true` counts as a
/// free name; a 400 or a 429 is a failed check, never an answer, and a 429 says how long
/// to stay away. Someone else can still take the name between check and submit, so the
/// signup error path stays as it is.
library;

import 'dart:convert';

import 'package:http/http.dart' as http;

const String usernameCheckUrl = 'https://alsrori.com/alsrori-username-check.php';

/// The site trims and lowercases the name itself and refuses anything over this.
const int usernameMaxLength = 32;

enum UsernameVerdict {
  /// The site says the name is free.
  available,

  /// The site says the name is gone: taken or reserved.
  taken,

  /// No answer we can use: a 400, a 429, a timeout or a broken body.
  unknown,
}

class UsernameCheckResult {
  const UsernameCheckResult(this.verdict, {this.reason, this.retryAfter});

  final UsernameVerdict verdict;

  /// `taken`, `reserved`, `invalid`, or the error name the site sent.
  final String? reason;

  /// Seconds to stay away after a 429.
  final int? retryAfter;
}

/// Reads the site's answer. Kept separate so the rules can be tested without the network.
UsernameCheckResult readUsernameCheck(int statusCode, String body) {
  Map<String, dynamic>? json;
  try {
    final decoded = jsonDecode(body);
    if (decoded is Map<String, dynamic>) json = decoded;
  } catch (_) {
    json = null;
  }
  if (statusCode == 429) {
    final retry = json?['retry_after'];
    return UsernameCheckResult(
      UsernameVerdict.unknown,
      reason: 'rate_limited',
      retryAfter: retry is num ? retry.toInt() : null,
    );
  }
  if (statusCode != 200 || json == null) {
    return UsernameCheckResult(UsernameVerdict.unknown, reason: json?['error']?.toString());
  }
  final reason = json['reason']?.toString();
  if (json['available'] == true) {
    return UsernameCheckResult(UsernameVerdict.available, reason: reason);
  }
  if (json['valid'] == false) {
    return UsernameCheckResult(UsernameVerdict.unknown, reason: reason ?? 'invalid');
  }
  return UsernameCheckResult(UsernameVerdict.taken, reason: reason);
}

/// The check itself, replaceable in tests so nothing reaches the network.
Future<UsernameCheckResult> Function(String username) usernameCheck = (username) async {
  final name = username.trim().toLowerCase();
  if (name.isEmpty || name.length > usernameMaxLength) {
    return const UsernameCheckResult(UsernameVerdict.unknown, reason: 'invalid');
  }
  try {
    final response = await http
        .get(Uri.parse('$usernameCheckUrl?username=${Uri.encodeQueryComponent(name)}'))
        .timeout(const Duration(seconds: 6));
    return readUsernameCheck(response.statusCode, response.body);
  } catch (_) {
    return const UsernameCheckResult(UsernameVerdict.unknown);
  }
};

/// Walks the candidates until the site calls one free, and answers the one to offer.
/// Stops at the first failed check rather than guessing, so a rate limit or a broken
/// answer never turns into a wrong suggestion.
Future<String> firstAvailableUsername(
  List<String> candidates,
  Future<UsernameCheckResult> Function(String username) check, {
  int maxTries = 4,
}) async {
  var last = candidates.isEmpty ? '' : candidates.first;
  var tries = 0;
  for (final candidate in candidates) {
    if (candidate.length > usernameMaxLength) continue;
    last = candidate;
    if (tries >= maxTries) break;
    tries++;
    final result = await check(candidate);
    if (result.verdict == UsernameVerdict.available) return candidate;
    if (result.verdict == UsernameVerdict.unknown) return last;
  }
  return last;
}
