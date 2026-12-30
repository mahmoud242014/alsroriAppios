import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/feed/ad_campaign_screens.dart';
import 'package:alsrori_app/screens/feed/money_gifts.dart' show moneyStatusFetcher;
import 'package:alsrori_app/utilities/ads_api.dart';

/// A city or an interest has to come from the site's own list. The site stores whatever it is
/// handed and then matches nobody, so a typed-in value is a campaign that silently never runs.
void main() {
  setUp(() {
    setWalletCaps({'ads_write': true, 'transfer': true, 'convert': true});
    moneyStatusFetcher = (path) async => {
          'statusCode': 200,
          'body': {
            'data': {'ads_app_enabled': 1, 'transfers_app_enabled': 1}
          }
        };
    adsCitiesFetcher = () async => const [
          AdsOption('القاهرة', 'القاهرة', countryId: '20', search: 'Cairo'),
          AdsOption('الجيزة', 'الجيزة', countryId: '20', search: 'Giza'),
        ];
    adsInterestsFetcher = () async => const [
          AdsOption('31', 'ملابس'),
          AdsOption('44', 'مطاعم'),
        ];
  });

  testWidgets('cities and interests are picked from the site list, not typed', (t) async {
    t.view.physicalSize = const Size(800, 3000);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(const MaterialApp(home: CampaignFormScreen()));
    await t.pumpAndSettle();

    /* no free-text field for either: the old form had a text box each */
    expect(find.widgetWithText(TextField, 'Cities (optional)'), findsNothing);
    expect(find.widgetWithText(TextField, 'Interests (optional)'), findsNothing);

    await t.tap(find.byKey(const ValueKey('ad-cities')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('ad-cities-dialog')), findsOneWidget);
    expect(find.byKey(const ValueKey('ad-cities-dialog-القاهرة')), findsOneWidget);
    expect(find.byKey(const ValueKey('ad-cities-dialog-الجيزة')), findsOneWidget);

    await t.tap(find.byKey(const ValueKey('ad-cities-dialog-القاهرة')));
    await t.pumpAndSettle();
    await t.tap(find.text('OK'));
    await t.pumpAndSettle();
    expect(find.text('Cities: 1'), findsOneWidget);

    await t.tap(find.byKey(const ValueKey('ad-interests')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('ad-interests-dialog-44')));
    await t.pumpAndSettle();
    await t.tap(find.text('OK'));
    await t.pumpAndSettle();
    expect(find.text('Interests: 1'), findsOneWidget);
  });

  testWidgets('the search narrows the list to what the site offers', (t) async {
    t.view.physicalSize = const Size(800, 3000);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(const MaterialApp(home: CampaignFormScreen()));
    await t.pumpAndSettle();

    await t.tap(find.byKey(const ValueKey('ad-cities')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('ad-cities-dialog-search')), 'Giza');
    await t.pumpAndSettle();

    /* the site's own alias is searchable too: the list is Arabic, the phone's keyboard may not be */
    expect(find.byKey(const ValueKey('ad-cities-dialog-الجيزة')), findsOneWidget);
    expect(find.byKey(const ValueKey('ad-cities-dialog-القاهرة')), findsNothing);
  });
}
