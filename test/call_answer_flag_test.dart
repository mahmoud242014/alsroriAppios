import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/call_api.dart';

/// The caller learns that the other side answered from `chat/calls/status`. The site's own row said
/// `answered=1, duration=31` while the screen sat on «connecting», because the screen only read the
/// `state` word. The flag counts as an answer now, wherever in the answer it sits.
void main() {
  group('the answered flag', () {
    test('a state word of answered is an answer', () {
      const s = CallStatus('answered', null);
      expect(s.isAnswered, isTrue);
    });

    test('answered: 1 with no state word is an answer too', () {
      const s = CallStatus('', null, answeredFlag: true);
      expect(s.isAnswered, isTrue);
      expect(s.isOver, isFalse);
    });

    test('ringing is not an answer', () {
      const s = CallStatus('ringing', null);
      expect(s.isAnswered, isFalse);
      expect(s.isOver, isFalse);
    });

    test('a call that ended is over, not answered', () {
      const s = CallStatus('ended', null, answeredFlag: true);
      expect(s.isOver, isTrue);
    });
  });
}
