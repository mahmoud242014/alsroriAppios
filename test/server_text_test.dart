import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/functions.dart';
import 'package:alsrori_app/utilities/money_text.dart';

/// The site writes some fields as HTML. These are the exact shapes it sent, taken from the ad
/// screens the owner photographed: an unclosed `span dir="ltr">` around a number, a currency
/// symbol on its own, an entity that was escaped twice.
void main() {
  test('markup around a number goes, the number stays', () {
    expect(cleanServerText('<span dir="ltr">988,655.00</span>'), '988,655.00');
    expect(cleanServerText('م.ج <span dir="ltr">50.00</span>'), 'م.ج 50.00');
    expect(cleanServerText('م.ج <span dir="ltr">1,000.00</span>'), 'م.ج 1,000.00');
    /* the opening bracket was cut before the text reached the app */
    expect(cleanServerText('span dir="ltr">999.00</&gt;'), '999.00');
    expect(cleanServerText('اليوم: span dir="ltr">999.00</> / ج.م <span dir="ltr">1.00</span>'),
        'اليوم: 999.00 / ج.م 1.00');
  });

  test('entities are decoded, even when escaped twice', () {
    expect(cleanServerText('&hearts;'), '\u2665');
    expect(cleanServerText('hearts&amp;'), 'hearts&');
    expect(cleanServerText('I&amp;#039;m'), "I'm");
  });

  test('an emoji or a symbol in the site\'s text is kept, never replaced', () {
    /* the cleaner removes markup, not characters: a heart in a campaign title stays a heart */
    expect(cleanServerText('حملة المطعم \u2665'), 'حملة المطعم \u2665');
    expect(cleanServerText('&amp;hearts;'), '\u2665');
    expect(cleanServerText('\u{1F600} رائع'), '\u{1F600} رائع');
    /* a broken byte is dropped: the site sent a replacement character, not a letter */
    expect(cleanServerText('حملة \uFFFD'), 'حملة');
    expect(cleanServerText('\uFFFDحملة\uFFFD'), 'حملة');
  });

  test('the local currency has one spelling', () {
    expect(normalizeCurrency('م.ج'), 'ج.م');
    expect(normalizeCurrency('ج م'), 'ج.م');
    expect(normalizeCurrency('USD'), 'USD');
  });

  test('a number is read out of whatever wrapped it', () {
    expect(serverNumber('<span dir="ltr">1,000.00</span>'), 1000);
    expect(serverNumber('م.ج <span dir="ltr">1</span>'), 1);
    expect(serverNumber(12.5), 12.5);
    expect(serverNumber('لا يوجد'), isNull);
  });

  test('money is printed the app way, not the server way', () {
    /* the site's own sample string carries the symbol, so it is learned from there */
    expect(moneyText('50.00 ج.م', 988655), '988,655.00\u00A0ج.م');
    expect(moneyText('50.00 ج.م', 1), '1.00\u00A0ج.م');
    expect(moneyText('0.75 ج.م', 0.75), '0.75\u00A0ج.م');
    expect(serverMoneyText('<span dir="ltr">1.00</span>', symbol: 'ج.م'), '1.00\u00A0ج.م');
    expect(serverMoneyText(null, formatted: 'ج.م <span dir="ltr">50.00</span>', symbol: 'ج.م'),
        '50.00\u00A0ج.م');
  });
}
