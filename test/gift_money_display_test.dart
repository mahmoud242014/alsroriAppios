import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/feed/money_gifts.dart';

/// The sheet showed "0 نقطة" for every gift because the catalogue's `points` is zero and the site
/// prices gifts in money. The display now uses the site's own formatted strings; the charge path is
/// untouched, which this test also pins: nothing here sends anything.
void main() {
  late Future<Map<String, dynamic>> Function(String) original;
  setUp(() => original = giftsFetcher);
  tearDown(() => giftsFetcher = original);

  testWidgets('the sheet shows the site\'s price and the wallet balance, not points',
      (tester) async {
    giftsFetcher = (path) async => {
          'statusCode': 200,
          'body': {
            'status': 'success',
            'data': {
              'app_enabled': 1,
              'can_send': 1,
              'viewer_points': 150766,
              'wallet_balance': 4501.6,
              'wallet_balance_formatted': 'ج4,501.60',
              'currency': 'EGP',
              'currency_symbol': 'ج',
              'charge_unit': 'money',
              'gifts': [
                {'id': 1, 'name': 'Lion', 'points': 0, 'price': 150, 'price_formatted': 'ج150.00', 'currency': 'EGP', 'image': 'uploads/gifts/lion.png'},
              ],
            },
          },
        };

    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: SendGiftSheet(to: {'user_id': 191, 'user_fullname': 'Kemo'})),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('ج150.00'), findsOneWidget, reason: 'the site\'s own money string');
    expect(find.textContaining('0 نقطة'), findsNothing, reason: 'a zero the app was handed');
    expect(find.textContaining('ج4,501.60'), findsOneWidget,
        reason: 'his balance, in the site\'s formatting');
  });
}
