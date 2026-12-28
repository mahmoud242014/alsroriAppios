import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/utilities/functions.dart';

/// The client's message read "استني </br> بقى عشان حوار الـ call" on the phone: the site stores a
/// message with its newlines turned into `<br>`, and the app drew the tags. These are the shapes
/// that reach the screen, and the one rule that flattens them.
void main() {
  test('a message written with nl2br shows as lines, not tags', () {
    expect(plainText('استني </br> بقى عشان حوار الـ call <br/> </br>'),
        'استني\nبقى عشان حوار الـ call');
    expect(plainText('سطر<br>سطرين'), 'سطر\nسطرين');
    expect(plainText('a<br />b'), 'a\nb');
  });

  test('escaped tags are tags too, and other markup is removed', () {
    expect(plainText('one &lt;br/&gt; two'), 'one\ntwo');
    expect(plainText('<p>hello</p><div>world</div>'), 'hello\n\nworld');
    expect(plainText('<span class="x">نص</span>'), 'نص');
    expect(plainText('5 < 6 and 7 > 3'), '5 < 6 and 7 > 3');
    expect(plainText('&amp; &#039;ok&#039;'), "& 'ok'");
  });

  test('a name or a caption with no markup is unchanged', () {
    expect(plainText('Mahmoud Ali'), 'Mahmoud Ali');
    expect(plainText('سعر 100 &amp; نص'), 'سعر 100 & نص');
  });

  test('the shared decoder now flattens markup for every surface that draws it', () {
    expect(decodeHtmlEntities('سطر<br/>سطر'), 'سطر\nسطر');
  });
}
