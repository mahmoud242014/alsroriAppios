import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/money_text.dart';

/* The site formats its money fields as HTML for its own templates, and the app was printing the
   markup: `<span dir="ltr">988,591.00</span> EGP` reached the gift panel as characters. These are
   the exact shapes it sends, raw and escaped once. */
void main() {
  test('a balance wrapped in a span loses the markup and keeps the amount', () {
    expect(moneyIsolated('<span dir="ltr">988,591.00</span> EGP'), '988,591.00 EGP');
  });

  test('an escaped span is decoded and then stripped', () {
    expect(moneyIsolated('&lt;span dir="ltr"&gt;988,591.00&lt;/span&gt; EGP'), '988,591.00 EGP');
  });

  test('a gift price comes out as the number the site meant', () {
    expect(moneyIsolated('&lt;span dir="ltr"&gt;150.00&lt;/span&gt; EGP'), '150.00 EGP');
    expect(moneyIsolated('<span dir="ltr">5.00</span>'), '5.00');
  });

  test('an amount with no symbol still gets the site currency', () {
    expect(moneyAmount('&lt;span dir="ltr"&gt;5.00&lt;/span&gt;'), '5.00\u00A0${MoneyFormat.symbol}');
  });

  test('the site\'s own non-breaking space survives untouched', () {
    expect(moneyIsolated('50.00\u00A0ج.م'), '50.00\u00A0ج.م');
    expect(moneyWithSymbol('-125,000.00'), '-125,000.00\u00A0${MoneyFormat.symbol}');
  });

  test('a tag whose opening bracket was eaten is still markup', () {
    /* exactly what the gift panel showed on the phone after 2.2.189 */
    expect(plainMoneyText('span dir="ltr">988,804.00</span> EGP'), '988,804.00 EGP');
    expect(plainMoneyText('span> dir="ltr">150.00</span>'), '150.00');
    expect(moneyIsolated('span dir="ltr">988,804.00</span> EGP'), '988,804.00 EGP');
  });

  test('an amount that is only a number is unchanged', () {
    expect(moneyIsolated('988,591.00'), '988,591.00');
    expect(moneySigned('125,000.00', outgoing: true), '\u2066-125,000.00\u2069\u00A0${MoneyFormat.symbol}');
  });
}
