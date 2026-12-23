import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/packages_api.dart';

/// The site's three package routes, read the way their contract describes them.
void main() {
  Map<String, dynamic> answer(Map<String, dynamic> data) => {
        'statusCode': 200,
        'body': {'status': 'success', 'data': data}
      };

  test('the plan list is read in the site order, with its own features map', () {
    final view = PackagesView.parse(answer({
      'packages_enabled': 1,
      'wallet_payment_enabled': 1,
      'wallet_enabled': 1,
      'pin_set': 1,
      'balance': '150.00',
      'balance_formatted': '150.00 ج.م',
      'current': null,
      'packages': [
        {
          'package_id': '3',
          'name': 'برو',
          'price': 50,
          'price_formatted': '50.00 ج.م',
          'color': '#00A3FF',
          'period': 'month',
          'period_num': 1,
          'period_label': 'شهرياً',
          'features': {'allowed_products': 5, 'ads_free': true, 'boost_posts': 2},
        },
        {'package_id': '7', 'name': 'بيزك', 'price': 10, 'price_formatted': '10.00 ج.م'},
      ],
    }));
    expect(view.canBuy, isTrue);
    expect(view.subscribed, isFalse);
    expect(view.packages.map((p) => p.id), ['3', '7']);
    expect(view.packages.first.periodLabel, 'شهرياً');
    expect(view.packages.first.features['allowed_products'], 5);
    expect(view.balanceFormatted, '150.00 ج.م');
  });

  test('a subscription that is already on is read with its expiry and days left', () {
    final view = PackagesView.parse(answer({
      'packages_enabled': 1,
      'wallet_payment_enabled': 1,
      'wallet_enabled': 1,
      'current': {'package_id': '3', 'name': 'برو', 'expires_at': '2027-01-22 13:00:00', 'days_left': 30},
      'packages': [],
    }));
    expect(view.subscribed, isTrue);
    expect(view.current!.name, 'برو');
    expect(view.current!.daysLeft, 30);
    expect(view.canBuy, isFalse, reason: 'nothing to sell when the list is empty');
  });

  test('the refusal message is split from its code', () {
    expect(splitRefusal('رصيدك لا يكفي||INSUFFICIENT_BALANCE'),
        (message: 'رصيدك لا يكفي', code: 'INSUFFICIENT_BALANCE'));
    expect(splitRefusal('حدث خطأ'), (message: 'حدث خطأ', code: ''));
    /* a sentence with || in it but no code stays whole */
    expect(splitRefusal('خطأ || في الاتصال').code, '');
  });

  test('each refusal code is read into the action the screen takes', () {
    SubscribeOutcome read(int status, String said) => SubscribeOutcome.read({
          'statusCode': status,
          'body': {'status': 'error', 'message': said}
        });

    expect(read(400, 'مفيش باسورد||NO_PIN').needsPinSetup, isTrue);
    expect(read(400, 'الباسورد غلط||PIN_WRONG').asksForPinAgain, isTrue);
    expect(read(400, 'الرصيد قليل||INSUFFICIENT_BALANCE').needsBalance, isTrue);
    final other = read(400, 'مش متاح||PACKAGES_DISABLED');
    expect(other.ok, isFalse);
    expect(other.code, 'PACKAGES_DISABLED');
    expect(other.message, 'مش متاح');
  });

  test('a success carries what the site charged and the new balance', () {
    final ok = SubscribeOutcome.read({
      'statusCode': 200,
      'body': {
        'status': 'success',
        'data': {
          'subscribed': true,
          'package_name': 'برو',
          'amount_formatted': '50.00 ج.م',
          'balance_formatted': '100.00 ج.م',
          'expires_at': '2027-01-22 13:00:00',
        }
      }
    });
    expect(ok.ok, isTrue);
    expect(ok.packageName, 'برو');
    expect(ok.balanceFormatted, '100.00 ج.م');
    expect(ok.replay, isFalse);
  });

  test('a replay is still a success, and says so', () {
    final ok = SubscribeOutcome.read({
      'statusCode': 200,
      'body': {
        'status': 'success',
        'replay': true,
        'data': {'package_name': 'برو'}
      }
    });
    expect(ok.ok, isTrue);
    expect(ok.replay, isTrue);
  });

  test('features are spelled out from the map, and a switched-off one is hidden', () {
    final lines = featureLines({
      'allowed_products': 5,
      'ads_free': true,
      'verification_badge_enabled': false,
      'boost_posts': 3,
      'boost_posts_enabled': false,
      'boost_pages': 2,
      'boost_pages_enabled': true,
      'free_points': 0,
      'allowed_blogs_categories': ['a', 'b'],
    });
    expect(lines.any((l) => l.contains('5')), isTrue, reason: 'products allowed');
    expect(lines.any((l) => l.contains('3')), isFalse, reason: 'a disabled boost is not shown');
    expect(lines.any((l) => l.contains('2')), isTrue, reason: 'the enabled boost is shown');
    expect(lines.any((l) => l.toLowerCase().contains('verification')), isFalse,
        reason: 'a false flag is not a feature');
    expect(lines.any((l) => l.contains(': 2')), isTrue, reason: 'two blog categories');
  });

  test('the balance after the plan is written the way the site writes money', () {
    expect(balanceAfterText(balanceFormatted: '150.00 ج.م', balance: 150, price: 50), '100.00 ج.م');
    expect(balanceAfterText(balanceFormatted: '150.00 ج.م', balance: 30, price: 50), '0.00 ج.م');
    /* a template with no digits falls back to a plain number rather than inventing a symbol */
    expect(balanceAfterText(balanceFormatted: '', balance: 30, price: 10), '20.00');
  });

  test('the expiry is shown as a day, and a string it cannot read is kept as sent', () {
    expect(packageDateText('2027-01-22 13:00:00'), '22/01/2027');
    expect(packageDateText('2027-01-22'), '22/01/2027');
    expect(packageDateText('قريباً'), 'قريباً');
  });

  test('a request waiting for the administration is read, and nothing can be bought', () {
    final view = PackagesView.parse(answer({
      'packages_enabled': 1,
      'wallet_payment_enabled': 1,
      'wallet_enabled': 1,
      'current': null,
      'pending': 1,
      'pending_request': {
        'package_id': '3',
        'package_name': 'برو',
        'price_formatted': '50.00 ج.م',
        'requested_at': '2026-12-23 14:00:00',
      },
      'packages': [
        {'package_id': '3', 'name': 'برو', 'price': 50, 'price_formatted': '50.00 ج.م'},
      ],
    }));
    expect(view.pending, isTrue);
    expect(view.subscribed, isFalse);
    expect(view.canBuy, isFalse, reason: 'a waiting request blocks a second one');
    expect(view.pendingRequest!.packageName, 'برو');
    expect(view.pendingRequest!.priceFormatted, '50.00 ج.م');
    expect(packageDateText(view.pendingRequest!.requestedAt), '23/12/2026');
  });

  test('a pending flag with no object still blocks buying', () {
    final view = PackagesView.parse(answer({
      'packages_enabled': 1,
      'wallet_payment_enabled': 1,
      'wallet_enabled': 1,
      'pending': {'package_id': '7', 'name': 'بيزك'},
      'packages': [
        {'package_id': '7', 'name': 'بيزك', 'price': 10},
      ],
    }));
    expect(view.pending, isTrue);
    expect(view.pendingRequest!.packageName, 'بيزك');
    expect(view.canBuy, isFalse);
  });

  test('the status route carries the waiting request when the list did not', () {
    final status = PackagesStatus.parse({
      'statusCode': 200,
      'body': {
        'status': 'success',
        'data': {
          'subscribed': 0,
          'pending_request': {'package_name': 'برو', 'requested_at': '2026-12-23 14:00:00'}
        }
      }
    });
    expect(status.subscribed, isFalse);
    expect(status.pendingRequest!.packageName, 'برو');
    final view = PackagesView.parse(answer({
      'packages_enabled': 1,
      'wallet_payment_enabled': 1,
      'wallet_enabled': 1,
      'packages': [
        {'package_id': '3', 'name': 'برو', 'price': 50},
      ],
    })).withPending(status.pendingRequest);
    expect(view.pending, isTrue);
    expect(view.canBuy, isFalse);
  });

  test('the status route reads a subscription that is on', () {
    final status = PackagesStatus.parse({
      'statusCode': 200,
      'body': {
        'status': 'success',
        'data': {
          'subscribed': 1,
          'package': {'package_id': '3', 'name': 'برو', 'expires_at': '2027-01-22 13:00:00', 'days_left': 30},
        }
      }
    });
    expect(status.subscribed, isTrue);
    expect(status.current!.daysLeft, 30);
    expect(status.pendingRequest, isNull);
  });
}
