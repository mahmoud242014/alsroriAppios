import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/utilities/user_identity.dart';

void main() {
  test('the label is the full name, never the identifier', () {
    expect(displayNameOf({'user_fullname': 'Mahmoud Ali', 'user_name': 'abxqzt'}), 'Mahmoud Ali');
    expect(displayNameOf({'user_name': 'abxqzt'}), 'abxqzt',
        reason: 'no marker and no name: the identifier is the only thing to draw');
    expect(displayNameOf({'user_firstname': 'Mahmoud', 'user_lastname': 'Ali'}), 'Mahmoud Ali');
  });

  test('an identifier is shown only when the server does not mark it generated', () {
    expect(displayNameOf({'user_name': 'mahmoud_ali'}), 'mahmoud_ali');
    expect(displayNameOf({'user_name': 'abxqzt'}), 'abxqzt',
        reason: 'letters alone are never proof that an identifier was generated');
    expect(displayNameOf({'user_name': 'abxqzt', 'user_name_generated': '1'}, fallback: 'مستخدم'),
        'مستخدم');
    expect(displayNameOf({'user_fullname': 'Mahmoud Ali', 'user_name_generated': 1}), 'Mahmoud Ali');
  });

  test('the public alias only appears when approved', () {
    expect(atHandleOf({'user_handle': 'mahmoud', 'handle_approved': '1'}), '@mahmoud');
    expect(atHandleOf({'user_handle': 'mahmoud', 'handle_approved': '0'}), isNull);
    expect(atHandleOf({'user_name': 'abxqzt'}), isNull);
  });

  test('a profile lookup prefers the id', () {
    expect(profileLookup({'user_id': '26', 'user_name': 'abxqzt'}),
        {'username': 'abxqzt', 'user_id': '26'},
        reason: 'the deployed server needs username; the staged one can use the id');
    expect(profileLookup({'user_name': 'mahmoud'}), {'username': 'mahmoud'});
  });

  test('the handle read follows the staged contract', () {
    final s = HandleState.parse({
      'verified': true,
      'handle_approved': true,
      'handle': 'mahmoud',
      'display_name': 'Mahmoud Ali',
      'pending': {'requested': 'mahmoud_ali', 'time': '2026-12-16 23:00:00'},
    });
    expect(s.verified, isTrue);
    expect(s.visibleHandle, 'mahmoud',
        reason: 'an approved handle stays visible while a new request is under review');
    expect(s.pendingHandle, 'mahmoud_ali');
    expect(s.pendingTime, '2026-12-16 23:00:00');
    expect(s.canRequest, isFalse, reason: 'one request at a time');
  });

  test('after a rejection the pending object is gone and a request is open again', () {
    final s = HandleState.parse({'verified': true, 'handle_approved': false, 'handle': ''});
    expect(s.hasPending, isFalse);
    expect(s.canRequest, isTrue);
    expect(s.visibleHandle, isNull, reason: 'a pending handle is never shown as if approved');
  });

  test('an unverified member cannot request', () {
    expect(HandleState.parse({'verified': false}).canRequest, isFalse);
    expect(HandleState.parse(null).canRequest, isFalse);
  });
}
