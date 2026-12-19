import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/feed/market_cart_screens.dart';
import 'package:alsrori_app/utilities/market_cart_api.dart';

Map<String, dynamic> ok(Map data) => {
      'statusCode': 200,
      'body': {'status': 'success', 'data': data}
    };
Map<String, dynamic> no(String message, int code) => {
      'statusCode': code,
      'body': {'status': 'error', 'message': message}
    };

Map<String, dynamic> cartPayload({int qty = 2, String total = '500.00 ج.م'}) => {
      'items': [
        {
          'post_id': '7',
          'name': 'دراجة هوائية',
          'price': '250.00',
          'price_formatted': '250.00 ج.م',
          'quantity': qty,
          'line_total': '500.00',
          'line_total_formatted': '500.00 ج.م',
          'stock': 5,
          'available': true,
          'is_digital': false,
          'condition': 'used',
          'seller_id': '3',
          'currency': 'EGP',
          'currency_symbol': 'ج.م',
          'photo': '',
          'url': 'https://alsrori.com/p/7',
        }
      ],
      'count': qty,
      'total': '500.00',
      'total_formatted': total,
    };

Widget wrap(Widget child) => MaterialApp(home: child);

void main() {
  test('the cart prints the site prices and never adds its own total', () async {
    final api = MarketCartApi(call: (path, {body}) async {
      expect(path, 'cart');
      return ok(cartPayload());
    });
    final cart = await api.cart();
    expect(cart.lines.single.priceFormatted, '250.00 ج.م');
    expect(cart.totalFormatted, '500.00 ج.م');
    expect(cart.count, 2);
  });

  test('a refusal keeps the site words', () async {
    final api = MarketCartApi(call: (path, {body}) async =>
        no('الكمية التي أدخلتها غير متوفرة', 400));
    await expectLater(
      api.update('7', 9),
      throwsA(isA<MarketRefused>()
          .having((e) => e.message, 'message', 'الكمية التي أدخلتها غير متوفرة')),
    );
  });

  test('checkout reads the orders and whether money is still owed', () async {
    final api = MarketCartApi(call: (path, {body}) async {
      expect(path, 'checkout');
      expect(body!['address_id'], '4');
      return ok({
        'orders_collection_id': '55',
        'order_ids': ['91', '92'],
        'total': '500.00',
        'total_formatted': '500.00 ج.م',
        'payment_required': false,
        'payment': <String, dynamic>{},
      });
    });
    final result = await api.checkout('4');
    expect(result.orderIds, ['91', '92']);
    expect(result.totalFormatted, '500.00 ج.م');
    expect(result.paymentRequired, isFalse);
  });

  testWidgets('an empty cart says so', (t) async {
    final api = MarketCartApi(call: (path, {body}) async =>
        ok({'items': <dynamic>[], 'count': 0, 'total': '0', 'total_formatted': '0.00 ج.م'}));
    await t.pumpWidget(wrap(CartScreen(api: api)));
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const Key('cart_empty')), findsOneWidget);
  });

  testWidgets('a quantity the site refuses shows the site sentence', (t) async {
    var n = 0;
    final api = MarketCartApi(call: (path, {body}) async {
      n++;
      if (path == 'cart') return ok(cartPayload());
      return no('الكمية التي أدخلتها غير متوفرة', 400);
    });
    await t.pumpWidget(wrap(CartScreen(api: api)));
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const ValueKey('cart_price_7')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('cart_plus_7')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    expect(find.text('الكمية التي أدخلتها غير متوفرة'), findsOneWidget);
    expect(n, 2);
  });

  testWidgets('the row carries the site total', (t) async {
    final api = MarketCartApi(
        call: (path, {body}) async => ok(cartPayload(total: '500.00 ج.م')));
    await t.pumpWidget(wrap(CartScreen(api: api)));
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    expect(find.text('500.00 ج.م'), findsOneWidget);
  });
}
