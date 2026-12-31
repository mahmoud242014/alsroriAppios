import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/feed/market_cart_screens.dart';
import 'package:alsrori_app/utilities/market_cart_api.dart';

Map<String, dynamic> ok(Map data) => {
      'statusCode': 200,
      'body': {'status': 'success', 'data': data}
    };

const cart = Cart(lines: [], count: 1, totalFormatted: '500.00 ج.م');

Widget wrap(Widget child) => MaterialApp(home: child);

void main() {

  testWidgets('checkout with nothing owed goes straight to the confirmation', (t) async {
    final calls = <String>[];
    final api = MarketCartApi(
        wallet: () async => ok({'balance_formatted': '20.00 ج.م'}), call: (path, {body}) async {
      calls.add(path);
      if (path == 'addresses') {
        return ok({
          'addresses': [
            {
              'address_id': '4',
              'title': 'المنزل',
              'country': 'EG',
              'city': 'القاهرة',
              'zip_code': '11511',
              'phone': '01000000000',
              'address': 'شارع تجريبي',
            }
          ]
        });
      }
      if (path == 'checkout') {
        return ok({
          'orders_collection_id': '55',
          'order_ids': ['91'],
          'total_formatted': '500.00 ج.م',
          'payment_required': false,
          'payment': <String, dynamic>{},
        });
      }
      return ok(<String, dynamic>{});
    });
    await t.pumpWidget(wrap(CheckoutScreen(cart: cart, api: api)));
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const Key('checkout_total')), findsOneWidget);
    await t.tap(find.byKey(const Key('checkout_place')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('confirmation_done')), findsOneWidget);
    expect(find.text('500.00 ج.م'), findsWidgets);
    expect(calls, containsAllInOrder(['addresses', 'checkout']));
  });

  testWidgets('money still owed: the wallet pays the collection, and a short balance is said',
      (t) async {
    final api = MarketCartApi(wallet: () async => ok({'balance_formatted': '20.00 ج.م'}), call: (path, {body}) async {
      if (path == 'addresses') {
        return ok({
          'addresses': [
            {'address_id': '4', 'title': 'المنزل', 'country': 'EG', 'city': 'القاهرة'}
          ]
        });
      }
      return ok({
        'orders_collection_id': '55',
        'order_ids': ['91'],
        'total_formatted': '500.00 ج.م',
        'payment_required': true,
        'payment': {'methods': ['wallet', 'paypal']},
      });
    });
    await t.pumpWidget(wrap(CheckoutScreen(cart: cart, api: api)));
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    await t.tap(find.byKey(const Key('checkout_place')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    /* no card form and no Play billing: the wallet is the only route, and the shortfall is said */
    expect(find.byKey(const Key('checkout_pay')), findsOneWidget);
    expect(find.byKey(const Key('checkout_balance')), findsOneWidget);
    /* no note sends him to the website: the refusal itself is the message */
      expect(find.byKey(const Key('checkout_topup_note')), findsNothing);
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('paying from the wallet shows the site\'s new balance and the order',
      (t) async {
    final api = MarketCartApi(
      wallet: () async => ok({'balance_formatted': '20.00 ج.م'}),
      call: (path, {body}) async {
        if (path == 'addresses') {
          return ok({
            'addresses': [
              {
                'address_id': '4',
                'title': 'المنزل',
                'country': 'مصر',
                'country_raw': 'EG',
                'city': 'القاهرة',
                'details': 'شارع تجريبي',
              }
            ]
          });
        }
        if (path == 'checkout') {
          return ok({
            'orders_collection_id': '55',
            'order_ids': ['91'],
            'total_formatted': '5.00 ج.م',
            'payment_required': true,
            'payment': {'methods': ['wallet']},
          });
        }
        if (path == 'pay-with-wallet') {
          expect(body!['orders_collection_id'], '55');
          return ok({
            'orders_collection_id': '55',
            'order_ids': ['91'],
            'paid': '5.00',
            'paid_formatted': '5.00 ج.م',
            'balance': '15.00',
            'balance_formatted': '15.00 ج.م',
          });
        }
        return ok(<String, dynamic>{});
      },
    );
    await t.pumpWidget(wrap(CheckoutScreen(cart: cart, api: api)));
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    await t.tap(find.byKey(const Key('checkout_place')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    await t.tap(find.byKey(const Key('checkout_pay')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('confirmation_done')), findsOneWidget);
    expect(find.text('5.00 ج.م'), findsWidgets);
  });

  testWidgets('a refused payment keeps the site sentence and the cart', (t) async {
    final api = MarketCartApi(
      wallet: () async => ok({'balance_formatted': '1.00 ج.م'}),
      call: (path, {body}) async {
        if (path == 'addresses') {
          return ok({
            'addresses': [
              {
                'address_id': '4',
                'title': 'المنزل',
                'country': 'مصر',
                'country_raw': 'EG',
                'city': 'القاهرة',
                'details': 'شارع تجريبي',
              }
            ]
          });
        }
        if (path == 'checkout') {
          return ok({
            'orders_collection_id': '55',
            'order_ids': ['91'],
            'total_formatted': '5.00 ج.م',
            'payment_required': true,
            'payment': const {},
          });
        }
        return {'statusCode': 400, 'body': {'status': 'error', 'message': 'رصيد محفظتك غير كافٍ'}};
      },
    );
    await t.pumpWidget(wrap(CheckoutScreen(cart: cart, api: api)));
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    await t.tap(find.byKey(const Key('checkout_place')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    await t.tap(find.byKey(const Key('checkout_pay')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('رصيد محفظتك غير كافٍ'), findsOneWidget);
    expect(find.byKey(const Key('checkout_pay')), findsOneWidget);
    expect(find.byKey(const Key('confirmation_done')), findsNothing);
  });

  testWidgets('a refused checkout shows the site sentence and stays on the screen', (t) async {
    final api = MarketCartApi(
        wallet: () async => ok({'balance_formatted': '20.00 ج.م'}), call: (path, {body}) async {
      if (path == 'addresses') {
        return ok({
          'addresses': [
            {'address_id': '4', 'title': 'المنزل', 'country': 'EG', 'city': 'القاهرة'}
          ]
        });
      }
      return {
        'statusCode': 403,
        'body': {'status': 'error', 'message': 'غير مصرح لك بتنفيذ هذا الإجراء'}
      };
    });
    await t.pumpWidget(wrap(CheckoutScreen(cart: cart, api: api)));
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    await t.tap(find.byKey(const Key('checkout_place')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('غير مصرح لك بتنفيذ هذا الإجراء'), findsOneWidget);
    expect(find.byKey(const Key('checkout_place')), findsOneWidget);
  });

  testWidgets('the address book posts the six fields the site asks for', (t) async {
    Map<String, dynamic>? sent;
    final api = MarketCartApi(
        wallet: () async => ok({'balance_formatted': '0.00 ج.م'}), call: (path, {body}) async {
      if (path == 'addresses') return ok({'addresses': <dynamic>[]});
      sent = body;
      return ok({
        'addresses': [
          {'address_id': '9', 'title': 'العمل', 'country': 'EG', 'city': 'الجيزة'}
        ]
      });
    });
    await t.pumpWidget(wrap(AddressesScreen(api: api)));
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const Key('addr_empty')), findsOneWidget);
    await t.tap(find.byKey(const Key('addr_add')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('addr_field_title')), 'العمل');
    await t.enterText(find.byKey(const ValueKey('addr_field_city')), 'الجيزة');
    await t.enterText(find.byKey(const ValueKey('addr_field_address')), 'شارع 9');
    /* the country defaults to the phone's own (Egypt here), from the app's list, and posts its
       ISO code rather than a name */
    await t.tap(find.byKey(const ValueKey('addr_save')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    expect(sent, isNotNull);
    expect(sent!.keys.toSet(), {'title', 'country', 'city', 'zip_code', 'phone', 'address'});
    /* the country is a two-letter code from the app's list, never a typed name */
    expect((sent!['country'] as String).length, 2);
    expect(find.text('العمل'), findsOneWidget);
  });
}
