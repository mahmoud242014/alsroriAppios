import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/money_text.dart';

/// The site prints money as the amount, one non-breaking space, then «ج.م». Every screen that
/// formats a price by itself has to print the same thing, whatever string the site hands it.
void main() {
  test('the order is the site\'s: amount, one non-breaking space, symbol', () {
    /* the string itself is plain; the right-to-left layout is what puts the symbol on the left,
       exactly as the site's own page does */
    expect(moneyText('50.00 ج.م', 50), '50.00\u00A0ج.م');
    expect(moneyAmount('250.00', currency: 'EGP'), '250.00\u00A0ج.م');
  });

  test('the symbol is read out of the site string, dots and all', () {
    expect(symbolOf('50.00 ج.م'), 'ج.م');
    expect(symbolOf('ج.م50.00'), 'ج.م');
    expect(symbolOf('ج.م 0.00'), 'ج.م');
    expect(symbolOf('\u200E50.00\u00A0ج.م'), 'ج.م');
    expect(symbolOf('12.50'), '');
  });

  test('an amount is the number, one non-breaking space, then the symbol', () {
    expect(moneyText('50.00 ج.م', 12.5), '12.50\u00A0ج.م');
    expect(moneyText('ج.م0.00', 1250), '1250.00\u00A0ج.م');
    /* no dot, no «ج», and never the two run together */
    expect(moneyText('ج.م0.00', 9).contains('جم'), isFalse);
    expect(moneyText('ج.م0.00', 9).startsWith('ج'), isFalse);
  });

  test('the site symbol is remembered, so a screen with no sample still prints it', () {
    MoneyFormat.learn('ج.م99.00');
    expect(moneyAmount('125.00'), '125.00\u00A0ج.م');
    expect(moneyAmount('125.00', currency: 'EGP'), '125.00\u00A0ج.م');
    /* a foreign price keeps its own code instead of being dressed as Egyptian */
    expect(moneyAmount('125.00', currency: 'USD'), '125.00\u00A0USD');
    expect(moneyAmount(''), '');
  });
}
