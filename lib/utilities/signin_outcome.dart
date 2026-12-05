/// What one sign-in attempt came back with, and how long the site says to wait.
///
/// The site answers every failure with HTTP 400 and `{"status":"error","message":...}`. Wrong
/// passwords 1 to 5 say "Please re-enter your password, The password you entered is incorrect";
/// from the 6th attempt, and for any attempt inside the lockout window (even with the right
/// password), it says "Your account is currently locked out. Please try again later!". The window
/// runs 600 seconds from the first failure, per user and per IP, and a successful sign-in resets
/// it. The site is being asked to add two optional fields to that body, `code`
/// (invalid_credentials | locked_out) and `retry_after` (seconds); this reader uses them when they
/// are there and falls back to the message text and a short backoff when they are not, so it works
/// before and after that change.
enum SignInKind {
  /// Signed in: the body carries the token and the user.
  ok,

  /// The password was right but the account wants a 2FA code.
  twoFactor,

  /// A wrong password (or username). The site counts these; the 5th one starts the lockout.
  invalidCredentials,

  /// The account is locked out right now. Nothing but waiting helps.
  lockedOut,

  /// Anything else: a 500, a malformed body, a message the app does not recognise. Treated as
  /// unconfirmed rather than as a wrong password, so it never looks like the user typed badly.
  other,
}

class SignInOutcome {
  const SignInOutcome({required this.kind, required this.message, this.retryAfter});

  final SignInKind kind;
  final String message;

  /// How long the site says to wait, when it says. Null when it only sent a message.
  final Duration? retryAfter;

  /// How long the app should hold the sign-in button after a lockout: what the site named when it
  /// named something, otherwise a short backoff. Never longer than the site's own window.
  Duration get holdOff => retryAfter ?? const Duration(seconds: 60);
}

/// The fallback wait when a lockout message carries no `retry_after`.
const Duration kLockoutBackoff = Duration(seconds: 60);

SignInOutcome readSignInOutcome(int? statusCode, Object? body) {
  final map = body is Map ? body : const {};
  final message = map['message'] is String ? map['message'] as String : '';
  final data = map['data'] is Map ? map['data'] as Map : const {};

  if (statusCode == 200) {
    if (data['2FA'] != null || map['2FA'] != null) {
      return SignInOutcome(kind: SignInKind.twoFactor, message: message);
    }
    return SignInOutcome(kind: SignInKind.ok, message: message);
  }

  if (statusCode == 400) {
    final code = '${map['code'] ?? ''}'.toLowerCase();
    final lower = message.toLowerCase();
    final retry = _seconds(map['retry_after']);
    if (code == 'locked_out' || lower.contains('locked out')) {
      return SignInOutcome(kind: SignInKind.lockedOut, message: message, retryAfter: retry);
    }
    if (code == 'invalid_credentials' || lower.contains('password you entered is incorrect')) {
      return SignInOutcome(kind: SignInKind.invalidCredentials, message: message);
    }
  }

  return SignInOutcome(kind: SignInKind.other, message: message);
}

Duration? _seconds(Object? value) {
  final n = value is num ? value.toInt() : int.tryParse('${value ?? ''}');
  // the site sends whole seconds left; 0 means the lockout just expired, which is a real answer,
  // while a negative or unreadable value means it sent nothing the app can trust.
  if (n == null || n < 0) return null;
  return Duration(seconds: n);
}
