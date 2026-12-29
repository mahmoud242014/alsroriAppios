import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/session_expired.dart';

/// A 401 ends the session only when the site says the member is not signed in.
///
/// The site's own wording is «أنت غير مسجل الدخول» and it is what a dead token answers. A 401 that
/// means something else - a wrong password on sign-in, or a refusal on one item - must not throw
/// the member out of the app.
void main() {
  test('the site saying "not signed in" is an ended session', () {
    expect(saysNotSignedIn(401, {'status': 'error', 'message': 'أنت غير مسجل الدخول'}), isTrue);
    expect(saysNotSignedIn(401, {'message': 'You are not signed in'}), isTrue);
    expect(saysNotSignedIn(401, {'message': 'Unauthenticated.'}), isTrue);
  });

  test('any other answer is not', () {
    expect(saysNotSignedIn(200, {'message': 'أنت غير مسجل الدخول'}), isFalse);
    expect(saysNotSignedIn(401, {'message': 'Wrong password'}), isFalse);
    expect(saysNotSignedIn(403, {'message': 'أنت غير مسجل الدخول'}), isFalse);
    expect(saysNotSignedIn(401, {'message': ''}), isFalse);
    expect(saysNotSignedIn(401, null), isFalse);
    expect(saysNotSignedIn(401, 'أنت غير مسجل الدخول'), isFalse);
  });
}
