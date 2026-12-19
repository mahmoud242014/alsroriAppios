import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/status_text.dart';

/// The site's vocabulary is the only source for these words. A code printed straight into a row
/// put English inside an Arabic screen; a made-up label is worse, so anything unknown is shown as
/// it arrived.
void main() {
  test('the six order states map, and the two odd spellings land on their states', () {
    for (final code in [
      'placed',
      'accepted',
      'packed',
      'shipped',
      'delivered',
      'canceled',
    ]) {
      /* no locale in a unit test: the key, not the Arabic */
      expect(orderStatusText(code), isNot(code));
    }
    expect(orderStatusText('in-transit'), orderStatusText('shipped'));
    expect(orderStatusText('cancelled'), orderStatusText('canceled'));
  });

  test('a code the site does not use is shown as it arrived', () {
    for (final code in ['pending', 'processing', 'refunded', 'disputed', 'completed']) {
      expect(orderStatusText(code), code, reason: 'not one of the six');
    }
    expect(orderStatusText(''), '');
  });

  test('the wallet status is a number: 0 waiting, 1 approved, anything else refused', () {
    expect(walletPaymentStatusText(0), 'Payment under review');
    expect(walletPaymentStatusText('1'), 'Payment approved');
    expect(walletPaymentStatusText(7), 'Payment refused');
    /* words from the site are its own: shown, not re-guessed */
    expect(walletPaymentStatusText('pending'), 'pending');
  });

  test('the five ticket states map', () {
    for (final code in ['opened', 'in_progress', 'pending', 'solved', 'closed']) {
      expect(ticketStatusText(code), isNot(code));
    }
    expect(ticketStatusText('escalated'), 'escalated');
  });
}
