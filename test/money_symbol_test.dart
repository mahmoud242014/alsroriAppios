import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/money_text.dart';

/// No amount is printed as a bare number. The site sends some amounts with the currency and some
/// without (the wallet history is the second kind), and a number with no currency is not money.
void main() {
  test('an amount that arrived without its symbol gets the site one', () {
    expect(moneyWithSymbol('50.00 ج.م'), '50.00 ج.م');
    expect(moneyWithSymbol('-125,000.00'), endsWith('ج.م'));
    expect(moneyWithSymbol('+10.00'), endsWith('ج.م'));
    expect(moneyWithSymbol('-125,000.00'), contains('125,000.00'));
  });

  test('an empty amount stays empty', () {
    expect(moneyWithSymbol(''), '');
  });
}
