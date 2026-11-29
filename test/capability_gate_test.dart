import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/screens/feed/ad_campaign_screens.dart';
import 'package:alsrori_app/screens/feed/wallet_actions.dart' show convertToWallet;

void main() {
  tearDown(() => walletCaps = null);

  test('a flag set to false blocks; missing flags and unknown caps do not', () {
    walletCaps = null;
    expect(capBlocked('transfer'), false);
    walletCaps = {'transfer': false, 'pin_set': true};
    expect(capBlocked('transfer'), true);
    expect(capBlocked('convert'), false);
    expect(capBlocked('pin_set'), false);
  });

  testWidgets('convert shows the unavailable message and sends nothing when gated', (t) async {
    walletCaps = {'convert': false, 'unavailable_message': 'Temporarily unavailable test'};
    var posted = false;
    late BuildContext ctx;
    await t.pumpWidget(MaterialApp(home: Builder(builder: (c) { ctx = c; return const SizedBox(); })));
    final f = convertToWallet(ctx, {'source': 'points', 'balance': 5, 'points_per_currency': 100}, (path, body) async { posted = true; return {'statusCode': 200}; });
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('unavailable-dialog')), findsOneWidget);
    expect(find.text('Temporarily unavailable test'), findsOneWidget);
    await t.tap(find.byType(TextButton));
    await t.pumpAndSettle();
    expect(await f, isNull);
    expect(posted, false);
  });
}
