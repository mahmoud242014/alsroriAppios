import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/screens/conversation/conversation_screen.dart';

void main() {
  test('the poll advances from the highest id drawn, not the last row', () {
    final thread = [
      {'message_id': '7', 'message': 'a'},
      {'message_id': '9', 'message': 'b'},
      {'message_id': '8', 'message': 'c'},
    ];
    expect(highestIdMessage(thread)!['message_id'], '9');
  });

  test('an empty thread asks from nothing', () {
    expect(highestIdMessage([]), isNull);
    expect(highestIdMessage(null), isNull);
  });

  test('a row without an id does not win over a numbered one', () {
    final thread = [
      {'message_id': '4'},
      {'message': 'no id here'},
    ];
    expect(highestIdMessage(thread)!['message_id'], '4');
  });

  test('a message already in the thread is recognised, so it is never drawn twice', () {
    final thread = [
      {'message_id': '11'},
      {'message_id': '12'},
    ];
    expect(chatHasMessage(thread, {'message_id': '12'}), isTrue);
    expect(chatHasMessage(thread, {'message_id': '13'}), isFalse);
    expect(chatHasMessage(thread, {'message_id': null}), isFalse);
  });
}
