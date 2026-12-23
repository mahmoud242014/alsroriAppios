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

  test('a success is a request now, with its own object and the new balance', () {
    final ok = SubscribeOutcome.read({
      'statusCode': 200,
      'body': {
        'status': 'success',
        'data': {
          'request': {
            'request_id': 12,
            'status': 'pending',
            'package_id': 1,
            'package_name': 'خطوة',
            'price': 100,
            'price_formatted': '100.00 EGP',
            'requested_at': '2026-12-23 15:10:00',
          },
          'balance': 9,
          'balance_formatted': '9.00 EGP',
        }
      }
    });
    expect(ok.ok, isTrue);
    expect(ok.isRequest, isTrue);
    expect(ok.request!.requestId, '12');
    expect(ok.request!.packageName, 'خطوة');
    expect(ok.request!.pending, isTrue);
    expect(ok.packageName, 'خطوة');
    expect(ok.balanceFormatted, '9.00 EGP');
    expect(ok.replay, isFalse);
  });

  test('a second request while one is waiting is its own code', () {
    final outcome = SubscribeOutcome.read({
      'statusCode': 400,
      'body': {'status': 'error', 'message': 'عندك طلب معلق||PENDING_REQUEST_EXISTS'}
    });
    expect(outcome.code, 'PENDING_REQUEST_EXISTS');
    expect(outcome.message, 'عندك طلب معلق');
    expect(outcome.ok, isFalse);
  });

  test('the status route carries the last finished request too', () {
    final status = PackagesStatus.parse({
      'statusCode': 200,
      'body': {
        'status': 'success',
        'data': {
          'subscribed': 0,
          'pending_request': null,
          'last_request': {'request_id': 9, 'status': 'rejected', 'package_name': 'برو'},
        }
      }
    });
    expect(status.pendingRequest, isNull);
    expect(status.lastRequest!.status, 'rejected');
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
        'request_id': 12,
        'status': 'pending',
        'package_id': '3',
        'package_name': 'برو',
        'price_formatted': '50.00 ج.م',
        'requested_at': '2026-12-23 14:00:00',
      },
      'packages': [
        {
          'package_id': '3',
          'name': 'برو',
          'price': 50,
          'price_formatted': '50.00 ج.م',
          'request': {'request_id': 12, 'status': 'pending'},
        },
      ],
    }));
    expect(view.pending, isTrue);
    expect(view.subscribed, isFalse);
    expect(view.packages.single.hasPendingRequest, isTrue,
        reason: 'the plan with the request has nothing to press');
    expect(view.pendingRequest!.packageName, 'برو');
    expect(view.pendingRequest!.requestId, '12');
    expect(view.pendingRequest!.priceFormatted, '50.00 ج.م');
    expect(packageDateText(view.pendingRequest!.requestedAt), '23/12/2026');
  });

  test('a request on one plan turns off that plan only, and the other plans stay', () {
    final view = PackagesView.parse(answer({
      'packages_enabled': 1,
      'wallet_payment_enabled': 1,
      'wallet_enabled': 1,
      'pending_request': {'request_id': 12, 'package_id': '7', 'package_name': 'بيزك', 'status': 'pending'},
      'packages': [
        {'package_id': '7', 'name': 'بيزك', 'price': 10, 'request': {'request_id': 12, 'status': 'pending'}},
        {'package_id': '3', 'name': 'برو', 'price': 50, 'request': null},
      ],
    }));
    expect(view.pending, isTrue);
    expect(view.packages.first.hasPendingRequest, isTrue);
    expect(view.packages.last.hasPendingRequest, isFalse);
    expect(view.canBuy, isTrue, reason: 'the other plan can still be asked for');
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
    })).withStatus(status);
    expect(view.pending, isTrue);
    expect(view.pendingRequest!.packageName, 'برو');
  });

  test('the status route completes the view with the subscription that is on', () {
    final status = PackagesStatus.parse({
      'statusCode': 200,
      'body': {
        'status': 'success',
        'data': {
          'subscribed': 1,
          'package': {'package_id': '3', 'name': 'برو'},
          'expires_at': '2027-01-22 13:00:00',
          'days_left': 30,
          'balance': '9.00',
          'balance_formatted': '9.00 EGP',
        }
      }
    });
    final view = PackagesView.parse(answer({
      'packages_enabled': 1,
      'wallet_payment_enabled': 1,
      'wallet_enabled': 1,
      'packages': [
        {'package_id': '3', 'name': 'برو', 'price': 50},
      ],
    })).withStatus(status);
    expect(view.subscribed, isTrue, reason: 'the list does not carry the subscription any more');
    expect(view.canBuy, isFalse);
    expect(view.current!.expiresAt, '2027-01-22 13:00:00');
    expect(view.current!.daysLeft, 30);
    expect(view.balanceFormatted, '9.00 EGP');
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

  test('a cancelled request answers with its own new state', () {
    final ok = CancelOutcome.read({
      'statusCode': 200,
      'body': {
        'status': 'success',
        'data': {
          'request': {'request_id': 12, 'status': 'cancelled'},
          'status': 'cancelled'
        }
      }
    });
    expect(ok.ok, isTrue);
    expect(ok.requestStatus, 'cancelled');
  });

  test('a cancel the site refuses keeps its code, so the screen can re-read the state', () {
    final notPending = CancelOutcome.read({
      'statusCode': 400,
      'body': {'status': 'error', 'message': 'الطلب مش في الانتظار||REQUEST_NOT_PENDING'}
    });
    expect(notPending.ok, isFalse);
    expect(notPending.code, 'REQUEST_NOT_PENDING');
    expect(notPending.message, 'الطلب مش في الانتظار');
    final gone = CancelOutcome.read({
      'statusCode': 404,
      'body': {'status': 'error', 'message': '||REQUEST_NOT_FOUND'}
    });
    expect(gone.code, 'REQUEST_NOT_FOUND');
    expect(gone.message, 'This request is no longer there.');
  });

  test('the refusal reason is read from last_request and shown as the site wrote it', () {
    final status = PackagesStatus.parse({
      'statusCode': 200,
      'body': {
        'status': 'success',
        'data': {
          'subscribed': 0,
          'pending_request': null,
          'last_request': {
            'request_id': 9,
            'status': 'rejected',
            'package_name': 'برو',
            'reject_reason': 'الرصيد غير كافٍ وقت المراجعة',
          },
        }
      }
    });
    expect(status.lastRequest!.rejectReason, 'الرصيد غير كافٍ وقت المراجعة');
  });
}
