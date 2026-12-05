import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/signin_outcome.dart';

Map<String, dynamic> body(String message, {String? code, Object? retryAfter}) => {
      'status': 'error',
      'message': message,
      if (code != null) 'code': code,
      if (retryAfter != null) 'retry_after': retryAfter,
    };

const wrongPassword = 'Please re-enter your password, The password you entered is incorrect';
const lockedOut = 'Your account is currently locked out. Please try again later!';

void main() {
  test('a 200 with a token is a signed-in outcome', () {
    final o = readSignInOutcome(200, {
      'status': 'success',
      'data': {'token': 't', 'user': {'user_id': 9}},
    });
    expect(o.kind, SignInKind.ok);
  });

  test('a 200 that asks for a code is the 2FA outcome', () {
    final o = readSignInOutcome(200, {
      'status': 'success',
      'data': {'2FA': true, 'user_id': 9, 'method': 'email'},
    });
    expect(o.kind, SignInKind.twoFactor);
  });

  test('a wrong password is a credential failure, not a lockout', () {
    final o = readSignInOutcome(400, body(wrongPassword));
    expect(o.kind, SignInKind.invalidCredentials);
    expect(o.retryAfter, isNull);
  });

  test('the lockout message alone is enough to recognise a lockout', () {
    final o = readSignInOutcome(400, body(lockedOut));
    expect(o.kind, SignInKind.lockedOut);
    expect(o.retryAfter, isNull, reason: 'the site named no wait');
    expect(o.holdOff, kLockoutBackoff, reason: 'so the app backs off on its own for a minute');
  });

  test('a lockout message with retry_after holds off exactly as long as the site said', () {
    final o = readSignInOutcome(400, body(lockedOut, retryAfter: 540));
    expect(o.kind, SignInKind.lockedOut);
    expect(o.retryAfter, const Duration(seconds: 540));
    expect(o.holdOff, const Duration(seconds: 540));
  });

  test('the machine-readable code works without reading the message', () {
    final o = readSignInOutcome(400, body('Something changed in the wording', code: 'locked_out', retryAfter: '120'));
    expect(o.kind, SignInKind.lockedOut);
    expect(o.holdOff, const Duration(seconds: 120));
  });

  test('the code alone marks a credential failure', () {
    final o = readSignInOutcome(400, body('reworded', code: 'invalid_credentials'));
    expect(o.kind, SignInKind.invalidCredentials);
  });

  test('a nonsense or missing retry_after is ignored rather than trusted', () {
    expect(readSignInOutcome(400, body(lockedOut, retryAfter: 'soon')).retryAfter, isNull);
    expect(readSignInOutcome(400, body(lockedOut, retryAfter: null)).retryAfter, isNull);
    expect(readSignInOutcome(400, body(lockedOut, retryAfter: -5)).retryAfter, isNull);
  });

  test('retry_after zero means the lockout just expired, so the button comes back at once', () {
    final o = readSignInOutcome(400, body(lockedOut, code: 'locked_out', retryAfter: 0));
    expect(o.kind, SignInKind.lockedOut);
    expect(o.retryAfter, Duration.zero);
    expect(o.holdOff, Duration.zero);
    expect(o.message, lockedOut, reason: 'the site wording is still shown');
  });

  test('a server error or an unknown message is not treated as a wrong password', () {
    expect(readSignInOutcome(500, body('Server error')).kind, SignInKind.other);
    expect(readSignInOutcome(400, body('Username not found')).kind, SignInKind.other);
    expect(readSignInOutcome(null, null).kind, SignInKind.other);
    expect(readSignInOutcome(400, 'not a map').kind, SignInKind.other);
  });

  test('the lockout wording is matched regardless of case', () {
    expect(readSignInOutcome(400, body('YOUR ACCOUNT IS CURRENTLY LOCKED OUT.')).kind, SignInKind.lockedOut);
  });
}
