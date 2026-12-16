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

  test('the handle read parses eligibility, current handle and a pending request', () {
    final s = HandleState.parse({
      'eligible': true,
      'user_handle': 'mahmoud',
      'user_fullname': 'Mahmoud Ali',
      'pending': {'handle': 'mahmoud_ali', 'status': 'pending'},
    });
    expect(s.eligible, isTrue);
    expect(s.current, 'mahmoud');
    expect(s.displayName, 'Mahmoud Ali');
    expect(s.pendingHandle, 'mahmoud_ali');
    expect(s.hasPending, isTrue);
    expect(HandleState.parse(null).eligible, isFalse);
  });
}
