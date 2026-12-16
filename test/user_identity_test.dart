import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/utilities/user_identity.dart';

void main() {
  test('the label is the full name, never the identifier', () {
    expect(displayNameOf({'user_fullname': 'Mahmoud Ali', 'user_name': 'abxqzt'}), 'Mahmoud Ali');
    expect(displayNameOf({'user_name': 'abxqzt'}), '');
    expect(displayNameOf({'user_firstname': 'Mahmoud', 'user_lastname': 'Ali'}), 'Mahmoud Ali');
  });

  test('a handle someone chose is still shown when there is no name', () {
    expect(displayNameOf({'user_name': 'mahmoud_ali'}), 'mahmoud_ali');
  });

  test('the public alias only appears when approved', () {
    expect(atHandleOf({'user_handle': 'mahmoud', 'handle_approved': '1'}), '@mahmoud');
    expect(atHandleOf({'user_handle': 'mahmoud', 'handle_approved': '0'}), isNull);
    expect(atHandleOf({'user_name': 'abxqzt'}), isNull);
  });

  test('a profile lookup prefers the id', () {
    expect(profileLookup({'user_id': '26', 'user_name': 'abxqzt'}), {'user_id': '26'});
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
