import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/status_text.dart';

/// The site sends status codes. A code printed straight into a row put English inside an Arabic
/// screen, which is the defect this closes.
void main() {
  test('a known code becomes a word, and an Arabic status is left alone', () {
    expect(statusText('placed'), 'Placed'); // no locale in a unit test: the key, not the Arabic
    expect(statusText('تم الطلب'), 'تم الطلب');
    expect(statusText(''), '');
  });

  test('a code the app does not know is shown as it arrived, never dropped', () {
    expect(statusText('awaiting_pickup'), 'awaiting_pickup');
  });
}
