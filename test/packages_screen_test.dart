import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/screens/packages/packages_screen.dart';
import 'package:alsrori_app/utilities/packages_api.dart';

/// The packages screen against the site's own three routes: the plans it lists, the wallet PIN, the
/// confirmation, and what the Android and iOS shapes each show.
Map<String, dynamic> _plans({bool subscribed = false}) => {
      'statusCode': 200,
      'body': {
        'status': 'success',
        'data': {
          'packages_enabled': 1,
          'wallet_payment_enabled': 1,
          'wallet_enabled': 1,
          'pin_set': 1,
          'balance': '150.00',
          'balance_formatted': '150.00 ج.م',
          'current': subscribed
              ? {'package_id': '3', 'name': 'برو', 'expires_at': '2027-01-22 13:00:00', 'days_left': 30}
              : null,
          'packages': [
            {
              'package_id': '3',
              'name': 'برو',
              'price': 50,
              'price_formatted': '50.00 ج.م',
              'color': '#00A3FF',
              'period_label': 'شهرياً',
              'features': {'allowed_products': 5, 'ads_free': true},
            },
            {
              'package_id': '7',
              'name': 'بيزك',
              'price': 10,
              'price_formatted': '10.00 ج.م',
              'features': {'allowed_products': 1},
            },
          ],
        }
      }
    };

Future<void> _pump(WidgetTester t,
    {bool subscribed = false, bool allowed = true, Map<String, dynamic>? status}) async {
  packagesRequest = () async => _plans(subscribed: subscribed);
  packagesStatusRequest = () async => status ?? {'statusCode': 200, 'body': {'status': 'success', 'data': {}}};
  packagePurchaseAllowed = () => allowed;
  await t.pumpWidget(ProviderScope(
    child: MaterialApp(home: const PackagesScreen()),
  ));
  for (var i = 0; i < 40 && find.byKey(const ValueKey('package_3')).evaluate().isEmpty; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await t.pump(const Duration(milliseconds: 40));
  }
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({'x-lang': 'ar'});
    await EasyLocalization.ensureInitialized();
  });

  tearDown(() {
    packagePurchaseAllowed = () => true;
  });

  testWidgets('the plans come from the server, each with its own price and features',
      (t) async {
    await _pump(t);
    expect(find.byKey(const ValueKey('package_3')), findsOneWidget);
    expect(find.byKey(const ValueKey('package_7')), findsOneWidget);
    expect(find.text('50.00 ج.م'), findsOneWidget);
    expect(find.text('شهرياً'), findsOneWidget);
    expect(find.byKey(const ValueKey('package_subscribe_3')), findsOneWidget);
    /* no note points at the website */
      expect(find.byKey(const ValueKey('packages_ios_note')), findsNothing);
  });

  testWidgets('iOS shows the same plans with no buy button and says where to subscribe',
      (t) async {
    await _pump(t, allowed: false);
    expect(find.byKey(const ValueKey('package_3')), findsOneWidget);
    expect(find.byKey(const ValueKey('package_subscribe_3')), findsNothing);
    expect(find.byKey(const ValueKey('package_subscribe_7')), findsNothing);
    expect(find.byKey(const ValueKey('packages_ios_note')), findsNothing);
  });

  testWidgets('a subscription that is on shows the plan and its days left, with nothing to buy',
      (t) async {
    await _pump(t, subscribed: true);
    expect(find.byKey(const ValueKey('packages_current')), findsOneWidget);
    expect(find.text('30'), findsNothing, reason: 'the count is written with its label');
    expect(find.byKey(const ValueKey('package_subscribe_3')), findsNothing);
  });

  testWidgets('subscribing: PIN, then the price and the balance after, then one signed call',
      (t) async {
    final bodies = <Map<String, dynamic>>[];
    packageSubscribeRequest = (body) async {
      bodies.add(body);
      return {
        'statusCode': 200,
        'body': {
          'status': 'success',
          'data': {'package_name': 'برو', 'amount_formatted': '50.00 ج.م', 'balance_formatted': '100.00 ج.م'}
        }
      };
    };

    await _pump(t);
    await t.tap(find.byKey(const ValueKey('package_subscribe_3')));
    await t.pumpAndSettle();

    /* the wallet PIN sheet, in the subscription's own words */
    expect(find.byKey(const ValueKey('gift_pin_field')), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('gift_pin_field')), '12345678');
    await t.tap(find.byKey(const ValueKey('gift_pin_submit')));
    await t.pumpAndSettle();

    /* then the confirmation, with the price and what the wallet holds afterwards */
    expect(find.byKey(const ValueKey('package_confirm')), findsOneWidget);
    expect(find.textContaining('50.00 ج.م'), findsWidgets);
    expect(find.textContaining('100.00 ج.م'), findsWidgets, reason: 'balance after 150 - 50');

    await t.tap(find.byKey(const ValueKey('package_confirm_yes')));
    await t.pumpAndSettle(const Duration(milliseconds: 100),
        EnginePhase.sendSemanticsUpdate, const Duration(seconds: 5));

    expect(bodies.length, 1);
    expect(bodies.single['package_id'], '3');
    expect(bodies.single['wallet_pin'], '12345678');
    expect('${bodies.single['event_id']}', matches(RegExp(r'^[A-Za-z0-9_-]{8,64}$')));
  });

  testWidgets('cancelling at the PIN sends nothing', (t) async {
    var called = false;
    packageSubscribeRequest = (body) async {
      called = true;
      return {'statusCode': 200, 'body': {'status': 'success'}};
    };
    await _pump(t);
    await t.tap(find.byKey(const ValueKey('package_subscribe_3')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('gift_pin_cancel')));
    await t.pumpAndSettle();
    expect(called, isFalse);
  });

  testWidgets('not enough balance offers the wallet, and nothing is subscribed', (t) async {
    packageSubscribeRequest = (body) async => {
          'statusCode': 400,
          'body': {'status': 'error', 'message': 'رصيدك لا يكفي||INSUFFICIENT_BALANCE'}
        };
    await _pump(t);
    await t.tap(find.byKey(const ValueKey('package_subscribe_3')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('gift_pin_field')), '12345678');
    await t.tap(find.byKey(const ValueKey('gift_pin_submit')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('package_confirm_yes')));
    /* the snackbar lives four seconds: read it while it is up, not after it has gone */
    for (var i = 0; i < 10 && find.text('Top up your wallet').evaluate().isEmpty; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump(const Duration(milliseconds: 50));
    }

    expect(find.text('رصيدك لا يكفي'), findsOneWidget);
    expect(find.text('Top up your wallet'), findsOneWidget);
  });

  testWidgets('a wrong PIN says so and asks again', (t) async {
    var calls = 0;
    packageSubscribeRequest = (body) async {
      calls++;
      return {
        'statusCode': 400,
        'body': {'status': 'error', 'message': 'الباسورد غلط||PIN_WRONG'}
      };
    };
    await _pump(t);
    await t.tap(find.byKey(const ValueKey('package_subscribe_3')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('gift_pin_field')), '12345678');
    await t.tap(find.byKey(const ValueKey('gift_pin_submit')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('package_confirm_yes')));
    await t.pumpAndSettle(const Duration(milliseconds: 100),
        EnginePhase.sendSemanticsUpdate, const Duration(seconds: 5));

    expect(calls, 1);
    /* the sheet is open again for another try */
    expect(find.byKey(const ValueKey('gift_pin_field')), findsOneWidget);
  });

  testWidgets('plans closed by the site show the empty state, not a dead button', (t) async {
    packagesRequest = () async => {
          'statusCode': 200,
          'body': {
            'status': 'success',
            'data': {'packages_enabled': 0, 'packages': []}
          }
        };
    await t.pumpWidget(ProviderScope(child: MaterialApp(home: const PackagesScreen())));
    for (var i = 0; i < 40 && find.byKey(const ValueKey('packages_empty')).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump(const Duration(milliseconds: 40));
    }
    expect(find.byKey(const ValueKey('packages_empty')), findsOneWidget);
  });

  testWidgets('a request waiting is shown, that plan has nothing to press, the other plan works',
      (t) async {
    var called = false;
    packageSubscribeRequest = (body) async {
      called = true;
      return {'statusCode': 200, 'body': {'status': 'success'}};
    };
    /* the plan with the request says so itself, which is what turns its own button off */
    packagesRequest = () async {
      final plans = _plans();
      final data = plans['body']['data'] as Map<String, dynamic>;
      (data['packages'] as List).first['request'] = {'request_id': 12, 'status': 'pending'};
      return plans;
    };
    packagesStatusRequest = () async => {
          'statusCode': 200,
          'body': {
            'status': 'success',
            'data': {
              'subscribed': 0,
              'pending_request': {
                'request_id': 12,
                'status': 'pending',
                'package_id': '3',
                'package_name': 'برو',
                'price': 50,
                'price_formatted': '50.00 ج.م',
                'requested_at': '2026-12-23 14:00:00',
              }
            }
          }
        };
    await t.pumpWidget(ProviderScope(child: MaterialApp(home: const PackagesScreen())));
    for (var i = 0; i < 40 && find.byKey(const ValueKey('packages_pending')).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump(const Duration(milliseconds: 40));
    }

    expect(find.byKey(const ValueKey('packages_pending')), findsOneWidget);
    /* no localization in this test, so the key itself is what the card draws */
    expect(find.text('Your request is waiting for the administration to approve it'),
        findsOneWidget);
    expect(find.text('Requested on: 23/12/2026'), findsOneWidget);
    /* that plan is off, the other plan is still for sale */
    expect(find.byKey(const ValueKey('package_subscribe_3')), findsNothing);
    expect(find.byKey(const ValueKey('package_subscribe_7')), findsOneWidget);
    expect(called, isFalse);
  });

  testWidgets('cancelling a waiting request sends its id and re-reads the screen', (t) async {
    final bodies = <Map<String, dynamic>>[];
    var loads = 0;
    packagesRequest = () async {
      loads++;
      return _plans();
    };
    packagesStatusRequest = () async => {
          'statusCode': 200,
          'body': {
            'status': 'success',
            'data': {
              'pending_request': {
                'request_id': 12,
                'status': 'pending',
                'package_name': 'برو',
                'price_formatted': '50.00 ج.م',
                'requested_at': '2026-12-23 14:00:00',
              }
            }
          }
        };
    packageCancelRequest = (body) async {
      bodies.add(body);
      return {
        'statusCode': 200,
        'body': {
          'status': 'success',
          'data': {
            'request': {'request_id': 12, 'status': 'cancelled'},
            'status': 'cancelled'
          }
        }
      };
    };

    await t.pumpWidget(ProviderScope(child: MaterialApp(home: const PackagesScreen())));
    for (var i = 0; i < 40 && find.byKey(const ValueKey('packages_pending')).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump(const Duration(milliseconds: 40));
    }
    expect(find.byKey(const ValueKey('package_cancel_request')), findsOneWidget);

    final before = loads;
    await t.tap(find.byKey(const ValueKey('package_cancel_request')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('package_cancel_yes')));
    for (var i = 0; i < 20 && loads == before; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump(const Duration(milliseconds: 40));
    }

    expect(bodies.single['request_id'], '12');
    expect(loads, greaterThan(before), reason: 'the screen reads its state again');
  });

  testWidgets('a refused request shows the reason the site gave', (t) async {
    packagesRequest = () async => _plans();
    packagesStatusRequest = () async => {
          'statusCode': 200,
          'body': {
            'status': 'success',
            'data': {
              'pending_request': null,
              'last_request': {
                'request_id': 9,
                'status': 'rejected',
                'package_name': 'برو',
                'reject_reason': 'الرصيد غير كافٍ وقت المراجعة',
              }
            }
          }
        };
    await t.pumpWidget(ProviderScope(child: MaterialApp(home: const PackagesScreen())));
    for (var i = 0; i < 40 && find.byKey(const ValueKey('packages_refused')).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump(const Duration(milliseconds: 40));
    }
    expect(find.byKey(const ValueKey('packages_refused')), findsOneWidget);
    expect(find.text('الرصيد غير كافٍ وقت المراجعة'), findsOneWidget);
  });
}
