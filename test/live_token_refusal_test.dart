import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/live_socket.dart';

/* A dead session is a sign-in, not a socket that will not open: the site says 401 with
   `invalid or expired session token`, and the app has to send the person back to sign in instead of
   sitting on a call that never rings. */
void main() {
  test('a 401 is the session, and the screen has to ask for a sign-in', () {
    final refused = liveTokenRefusal(401);
    expect(refused.needsSignIn, isTrue);
    expect(refused.statusCode, 401);
  });

  test('anything else is the socket, and retrying is right', () {
    for (final code in [400, 403, 500, 503]) {
      final refused = liveTokenRefusal(code);
      expect(refused.needsSignIn, isFalse, reason: 'status $code is not a session problem');
      expect(refused.statusCode, code);
    }
  });
}
