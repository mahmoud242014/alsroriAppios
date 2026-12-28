import 'dart:convert';

import 'package:google_sign_in/google_sign_in.dart';
import 'dart:io';
/* The Google path, as far as it can be tested without a phone or a Google account: the shapes the
   site can answer an ID token with, and the guard that keeps a build with no client ID from
   offering the button. */
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/google_auth.dart';

Map<String, dynamic> _answer(int code, Object? body) => {'statusCode': code, 'body': body};

void main() {
  group('the site answer to a Google ID token', () {
    test('a normal session is the same payload a password sign-in returns', () {
      final outcome = sessionOutcomeFromResponse(_answer(200, {
        'status': 'success',
        'data': {
          'token': 'abc123',
          'user': {'user_id': 7, 'user_name': 'mahmoud'},
        },
      }));
      expect(outcome.ok, isTrue);
      expect(outcome.session!['token'], 'abc123');
      expect((outcome.session!['user'] as Map)['user_id'], 7);
    });

    test('an account that already has a password is reported as that, not as a generic failure', () {
      final outcome = sessionOutcomeFromResponse(_answer(409, {
        'status': 'error',
        'message': 'This email already has a password account',
      }));
      expect(outcome.problem, GoogleSignInProblem.linkedToPassword);
      expect(outcome.session, isNull);
    });

    test('the site refusing in Arabic is still read as the password case', () {
      final outcome = sessionOutcomeFromResponse(_answer(422, {
        'status': 'error',
        'message': 'هذا البريد مرتبط بحساب له كلمة مرور',
      }));
      expect(outcome.problem, GoogleSignInProblem.linkedToPassword);
    });

    test('the 409 keeps the site\'s own Arabic line for the screen', () {
      final outcome = sessionOutcomeFromResponse(_answer(409, {
        'status': 'error',
        'message': 'هذا البريد مرتبط بحساب له كلمة مرور. سجّل الدخول بكلمة المرور.',
      }));
      expect(outcome.problem, GoogleSignInProblem.linkedToPassword);
      expect(outcome.message, contains('كلمة مرور'));
    });

    test('an unverified email is its own problem, with the site words kept', () {
      final outcome = sessionOutcomeFromResponse(_answer(403, {
        'status': 'error',
        'message': 'البريد الإلكتروني غير موثّق',
      }));
      expect(outcome.problem, GoogleSignInProblem.unverifiedEmail);
      expect(outcome.message, 'البريد الإلكتروني غير موثّق');
    });

    test('a switched-off Google door is its own problem', () {
      final outcome = sessionOutcomeFromResponse(_answer(503, {
        'status': 'error',
        'message': 'تسجيل الدخول بجوجل متوقف',
      }));
      expect(outcome.problem, GoogleSignInProblem.disabled);
    });

    test('a missing or bad token is a generic failure, not a person\'s mistake', () {
      expect(sessionOutcomeFromResponse(_answer(400, {'status': 'error'})).problem,
          GoogleSignInProblem.other);
      expect(sessionOutcomeFromResponse(_answer(401, {'status': 'error'})).problem,
          GoogleSignInProblem.other);
    });

    test('a 200 with no token is not treated as a signed-in session', () {
      final outcome = sessionOutcomeFromResponse(_answer(200, {
        'status': 'success',
        'data': {'user': {'user_id': 7}},
      }));
      expect(outcome.ok, isFalse);
      expect(outcome.problem, GoogleSignInProblem.other);
    });

    test('a server error keeps the site words for the screen to show', () {
      final outcome = sessionOutcomeFromResponse(_answer(500, {
        'status': 'error',
        'message': 'Something went wrong',
      }));
      expect(outcome.problem, GoogleSignInProblem.other);
      expect(outcome.message, 'Something went wrong');
    });

    test('a body that is not a map is a failure, not a crash', () {
      final outcome = sessionOutcomeFromResponse(_answer(200, 'not json'));
      expect(outcome.ok, isFalse);
    });
  });

  test('iOS uses both the native OAuth client and the server audience', () {
    final config = googleClientConfiguration(isIOS: true, iosClientId: 'ios-client', webClientId: 'web-client');
    expect(config.clientId, 'ios-client');
    expect(config.serverClientId, 'web-client');
    expect(config.ready, isTrue);
    expect(googleClientConfiguration(isIOS: true, iosClientId: 'ios-client', webClientId: '').ready, isFalse);
    expect(googleClientConfiguration(isIOS: true, iosClientId: '', webClientId: 'web-client').ready, isFalse);
  });

  test('Android keeps the web/server ID without needing an iOS client', () {
    final config = googleClientConfiguration(isIOS: false, iosClientId: '', webClientId: 'web-client');
    expect(config.clientId, isNull);
    expect(config.serverClientId, 'web-client');
    expect(config.ready, isTrue);
  });

  test('a build with no client ID cannot run the flow', () async {
    /* the define is absent in the test binary, which is exactly the build state this guards */
    expect(googleSignInReady, isFalse);
    final outcome = await continueWithGoogle();
    expect(outcome.problem, GoogleSignInProblem.unavailable);
  });

  test('Play Services answering "Account reauth failed" is its own problem, not a cancel', () async {
    final outcome = googleProblemFromException(const GoogleSignInException(
      code: GoogleSignInExceptionCode.canceled,
      description: 'Account reauth failed. [16]',
    ));
    expect(outcome.problem, GoogleSignInProblem.reauthRequired);
    expect(outcome.detail.contains('reauth'), isTrue,
        reason: 'the plugin\'s own words ride along so the log and the screen can show them');
  });

  test('the reauth sentence is translated, not a raw key', () async {
    const key =
        'Google needs you to sign in to your account on this phone again. Open the phone settings, Accounts, Google, remove the account and add it back, then try once more. You can sign in with your password meanwhile.';
    for (final file in ['assets/translations/ar-SA.json', 'assets/translations/en-US.json']) {
      final raw = await File(file).readAsString();
      expect(raw.contains(key), isTrue, reason: '$file carries the reauth sentence');
      final map = jsonDecode(raw) as Map<String, dynamic>;
      expect((map[key] ?? '').toString().trim().isNotEmpty, isTrue, reason: '$file fills it in');
    }
  });
}
