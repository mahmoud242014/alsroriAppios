import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/utilities/functions.dart';

void main() {
  test('entities decode through more than one escaping layer', () {
    expect(decodeHtmlEntities('I&amp;#039;m Mahmoud Ali'), "I'm Mahmoud Ali");
    expect(decodeHtmlEntities('a &amp; b'), 'a & b');
    expect(decodeHtmlEntities('&amp;lt;b&amp;gt;'), '<b>');
    expect(decodeHtmlEntities(null), '');
  });

  test('decoding produces text, never markup that a caller would parse', () {
    /* the decoded value is a plain string; nothing here turns it into widgets */
    expect(decodeHtmlEntities('&lt;script&gt;alert(1)&lt;/script&gt;'), '<script>alert(1)</script>');
  });

  test('a chat body is the longest field the site filled', () {
    expect(chatMessageText({'message_decoded': 'م', 'text': 'السلام عليكم'}), 'السلام عليكم');
    expect(chatMessageText({'message_decoded': 'السلام عليكم'}), 'السلام عليكم');
    expect(chatMessageText({'text': 'مرحبا'}), 'مرحبا');
    expect(chatMessageText({'message_decoded': null, 'text': null}), '');
    expect(chatMessageText({'message_decoded': <String>['أ', 'ه']}), 'أه');
  });
}
