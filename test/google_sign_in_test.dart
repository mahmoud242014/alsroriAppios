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

  test('a build with no client ID cannot run the flow', () async {
    /* the define is absent in the test binary, which is exactly the build state this guards */
    expect(googleSignInReady, isFalse);
    final outcome = await continueWithGoogle();
    expect(outcome.problem, GoogleSignInProblem.unavailable);
  });
}
