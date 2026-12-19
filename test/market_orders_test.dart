import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/feed/market_orders_screens.dart';

/// A response shaped like the site's: data, count, has_more inside body.
Map<String, dynamic> _answer(List<Map> rows, {int? count, bool? hasMore, String? monthly}) => {
      'statusCode': 200,
      'body': {
        'data': rows,
        'count': count ?? rows.length,
        if (hasMore != null) 'has_more': hasMore,
        if (monthly != null) 'monthly_sales': monthly,
      }
    };

Widget _wrap(Widget child) => MaterialApp(
      locale: const Locale('en', 'US'),
      home: child,
    );

void main() {
  orderActionsTests();
  orderDetailTests();

  tearDown(() {
    marketOrdersFetcher = null;
    marketSalesFetcher = null;
  });

  group('an order row', () {
    test('reads the site field names and keeps a money line', () {
      final row = MarketOrderRow.from({
        'order_id': '12',
        'sub_total': '250',
        'status': 'pending',
        'insert_time': '2026-12-10',
        'items': [
          {'post': {'text': 'Nikon camera'}}
        ],
      }, isSale: false, currency: 'EGP');
      expect(row.id, '12');
      expect(row.title, 'Nikon camera');
      expect(row.totalLine, '250.00\u00A0ج.م'.replaceAll('.00', ''));
      expect(row.otherParty, '');
      expect(row.date, '2026-12-10');
    });

    test('an empty row invents nothing', () {
      final row = MarketOrderRow.from({}, isSale: true);
      expect(row.id, '');
      expect(row.title, '');
      expect(row.totalLine, '');
    });

    test('an unknown currency code is shown as the code, never as a wrong symbol', () {
      final row = MarketOrderRow.from({'sub_total': '10'}, isSale: false, currency: 'QAR');
      expect(row.totalLine, '10\u00A0QAR');
    });

    test('the other party is the buyer on a sale and the seller on a purchase', () {
      final sale = MarketOrderRow.from({'buyer_fullname': 'Ahmed', 'buyer_id': '3'}, isSale: true);
      final purchase = MarketOrderRow.from({'seller_fullname': 'Sara', 'seller_id': '9'}, isSale: false);
      final purchaseNoName = MarketOrderRow.from({'seller_id': '9'}, isSale: false);
      expect(sale.otherParty, 'Ahmed');
      expect(purchase.otherParty, 'Sara');
      expect(purchaseNoName.otherParty, '9');
    });
  });

  group('the page', () {
    test('count and has_more are read from the body, as strings too', () {
      final page = MarketOrderPage.from({
        'statusCode': 200,
        'body': {
          'data': [
            {'order_id': '1'}
          ],
          'count': '7',
          'has_more': 1,
          'monthly_sales': '430',
          'currency': 'EGP'
        }
      }, isSale: true);
      expect(page.rows.single.currency, 'EGP');
      expect(page.rows.length, 1);
      expect(page.count, 7);
      expect(page.hasMore, isTrue);
      expect(page.monthlySales, '430');
    });
  });

  group('the orders screen', () {
    testWidgets('an empty list is a plain empty state, not an error', (t) async {
      var asked = 0;
      marketOrdersFetcher = (q) async {
        asked += 1;
        return _answer([], count: 0, hasMore: false);
      };
      await t.pumpWidget(_wrap(const MyOrdersScreen()));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      await t.pump(const Duration(milliseconds: 300));
      expect(asked, 1);
      expect(find.byKey(const ValueKey('market_empty')), findsOneWidget);
      expect(find.text('No orders yet.'), findsOneWidget);
    });

    testWidgets('rows render with their status and money line', (t) async {
      marketOrdersFetcher = (q) async => _answer([
            {
              'order_id': '5',
              'status': 'delivered',
              'sub_total': '99',
              'items': [
                {'post': {'text': 'Desk lamp'}}
              ],
            },
          ], count: 1, hasMore: false);
      await t.pumpWidget(_wrap(const MyOrdersScreen()));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      await t.pump(const Duration(milliseconds: 300));
      expect(find.text('Desk lamp'), findsOneWidget);
      expect(find.textContaining('delivered'), findsOneWidget);
      /* the amount, one non-breaking space, then the site's symbol */
      expect(find.textContaining('99\u00A0ج.م'), findsOneWidget);
    });

    testWidgets('the sales screen asks the sales route and shows the month total', (t) async {
      final askedPaths = <String>[];
      marketSalesFetcher = (q) async {
        askedPaths.add(q['offset'] ?? '');
        return _answer([
          {
            'order_id': '9',
            'final_price': '40',
            'items': [
              {'post': {'text': 'Chair'}}
            ],
          }
        ], count: 1, hasMore: false, monthly: '410');
      };
      await t.pumpWidget(_wrap(const MySalesScreen()));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      await t.pump(const Duration(milliseconds: 300));
      expect(askedPaths.first, '0');
      expect(find.textContaining('410'), findsOneWidget);
      expect(find.text('Chair'), findsOneWidget);
    });

    testWidgets('a failed answer offers a retry instead of an empty screen', (t) async {
      var calls = 0;
      marketOrdersFetcher = (q) async {
        calls += 1;
        if (calls == 1) return {'statusCode': 500, 'body': {}};
        return _answer([
          {
            'order_id': '3',
            'items': [
              {'post': {'text': 'Lamp'}}
            ],
          }
        ]);
      };
      await t.pumpWidget(_wrap(const MyOrdersScreen()));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      await t.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const ValueKey('market_retry')), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('market_retry')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      await t.pump(const Duration(milliseconds: 300));
      expect(find.text('Lamp'), findsOneWidget);
    });
  });
}

void orderActionsTests() {
  group('what an order offers', () {
    test('a buyer with an open order can cancel, and the consequence names the wallet', () {
      final a = orderActionsFor(isSale: false, status: 'pending');
      expect(a.length, 1);
      expect(a.first.status, 'canceled');
      expect(a.first.destructive, isTrue);
      expect(a.first.consequence.toLowerCase(), contains('wallet'));
    });

    test('a seller with an open order can only ship it', () {
      final a = orderActionsFor(isSale: true, status: 'pending');
      expect(a.single.status, 'shipped');
    });

    test('a seller is never offered delivered', () {
      final a = orderActionsFor(isSale: true, status: 'shipped');
      expect(a, isEmpty);
    });

    test('a buyer confirms arrival only once it shipped', () {
      expect(orderActionsFor(isSale: false, status: 'shipped').single.status, 'delivered');
      expect(orderActionsFor(isSale: false, status: 'delivered'), isEmpty);
      expect(orderActionsFor(isSale: false, status: 'canceled'), isEmpty);
    });

    test('a finished order offers nothing', () {
      expect(orderActionsFor(isSale: false, status: 'delivered'), isEmpty);
      expect(orderActionsFor(isSale: true, status: 'delivered'), isEmpty);
    });
  });
}

void orderDetailTests() {
  testWidgets('a buyer sees the cancel warning and the tap is what sends the status', (t) async {
    final sent = <Map<String, String>>[];
    marketOrderFetcher = (id) async => {
          'statusCode': 200,
          'body': {
            'data': {
              'order_id': id,
              'status': 'pending',
              'buyer': {'name': 'Mahmoud'},
              'seller': {'name': 'Sara'},
              'items': [
                {'title': 'Desk lamp', 'price': '99'}
              ],
            }
          }
        };
    marketOrderStatusPoster = (id, body) async {
      sent.add({'id': id, ...body});
      return {'statusCode': 200, 'body': {'message': 'Order updated'}};
    };
    addTearDown(() {
      marketOrderStatusPoster = null;
      marketOrderFetcher = null;
    });

    await t.pumpWidget(_wrap(const OrderDetailScreen(orderId: '7')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));

    await t.tap(find.byKey(const ValueKey('order_action_canceled')));
    await t.pump();
    expect(find.textContaining('wallet'), findsOneWidget);
    expect(sent, isEmpty, reason: 'nothing is sent until the confirmation');

    await t.tap(find.byKey(const ValueKey('order_action_confirm')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(sent.single['status'], 'canceled');
    expect(sent.single['id'], '7');
  });

  testWidgets('dismissing the confirmation sends nothing', (t) async {
    final sent = <Map<String, String>>[];
    marketOrderFetcher = (id) async => {
          'statusCode': 200,
          'body': {
            'data': {'order_id': id, 'status': 'pending'}
          }
        };
    marketOrderStatusPoster = (id, body) async {
      sent.add(body);
      return {'statusCode': 200, 'body': {}};
    };
    addTearDown(() {
      marketOrderStatusPoster = null;
      marketOrderFetcher = null;
    });

    await t.pumpWidget(_wrap(const OrderDetailScreen(orderId: '8')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.byKey(const ValueKey('order_action_canceled')));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('order_action_cancel')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    expect(sent, isEmpty);
  });

  group('tracking lines', () {
    testWidgets('both lines print on an order, and «لا يوجد» when the seller has not filled them',
        (t) async {
      marketOrderFetcher = (id) async => {
            'statusCode': 200,
            'body': {
              'status': 'success',
              'currency': 'EGP',
              'data': {
                'order_id': '12',
                'status': 'placed',
                'insert_time': '2026-12-18 10:00:00',
                'sub_total': '250.00',
                'items': [
                  {'post': {'text': 'Nikon camera'}}
                ],
              },
            },
          };
      await t.pumpWidget(_wrap(const OrderDetailScreen(orderId: '12')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      await t.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const ValueKey('order_tracking_number')), findsOneWidget);
      expect(find.byKey(const ValueKey('order_tracking_link')), findsOneWidget);
      /* the empty state is the site's word, twice - one per line */
      expect(find.text('Not available'), findsNWidgets(2));
      expect(find.byKey(const ValueKey('order_placed_at')), findsOneWidget);
    });

    testWidgets('a filled tracking number is shown as the seller typed it', (t) async {
      marketOrderFetcher = (id) async => {
            'statusCode': 200,
            'body': {
              'status': 'success',
              'currency': 'EGP',
              'data': {
                'order_id': '13',
                'status': 'shipped',
                'tracking_number': 'EG123456789',
                'tracking_link': 'https://carrier.example/track/EG123456789',
                'items': [
                  {'post': {'text': 'Lamp'}}
                ],
              },
            },
          };
      await t.pumpWidget(_wrap(const OrderDetailScreen(orderId: '13')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      await t.pump(const Duration(milliseconds: 300));
      expect(find.text('EG123456789'), findsOneWidget);
      expect(find.text('https://carrier.example/track/EG123456789'), findsOneWidget);
    });
  });

  testWidgets('an order the site refuses shows the site\'s own words, not a blank screen',
      (t) async {
    marketOrderFetcher = (id) async => {
          'statusCode': 403,
          'body': {'status': 'error', 'message': 'هذا الطلب غير متاح لك'},
        };
    await t.pumpWidget(_wrap(const OrderDetailScreen(orderId: '99')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('هذا الطلب غير متاح لك'), findsOneWidget);
  });
}
