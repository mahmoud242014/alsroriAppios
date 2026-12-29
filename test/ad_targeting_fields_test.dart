import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/feed/ad_campaign_screens.dart';
import 'package:alsrori_app/screens/feed/money_gifts.dart' show moneyStatusFetcher;

/// The create form has to offer every targeting field the contract names, not only the ones it
/// happened to have: the client said "targeting and placement are not among the choices".
void main() {
  setUp(() {
    setWalletCaps({'ads_write': true, 'transfer': true, 'convert': true});
    moneyStatusFetcher = (path) async => {
          'statusCode': 200,
          'body': {
            'data': {'ads_app_enabled': 1, 'transfers_app_enabled': 1}
          }
        };
  });

  testWidgets('every contract field is on the form', (t) async {
    t.view.physicalSize = const Size(800, 3000);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(const MaterialApp(home: CampaignFormScreen()));
    await t.pumpAndSettle();

    for (final key in [
      'ad-placement',
      'ad-objective',
      'ad-daily',
      'ad-gender',
      'ad-rel',
      'ad-countries',
      'ad-age-min',
      'ad-age-max',
      'ad-cities',
      'ad-interests',
      'ad-allow-messages',
      'ad-cta',
    ]) {
      expect(find.byKey(ValueKey(key)), findsOneWidget, reason: '$key is missing from the form');
    }
  });
}
