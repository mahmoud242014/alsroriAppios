import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/screens/feed/funding_screen.dart';
import 'package:alsrori_app/screens/feed/offer_write_screen.dart';
import 'package:alsrori_app/screens/feed/offers_screen.dart';
import 'package:alsrori_app/utilities/module_flags.dart';

/// The site's module switches are numbers, and its own rule decides whether the two create entries
/// exist at all. The offer form takes the site's category list when it sends one.
ModuleFlags _flags(Map<String, dynamic> data) => ModuleFlags(data);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(() {
    moduleFlagsReader = () async => null;
  });

  test('the switches are read as numbers, and a missing one is off', () {
    final f = _flags({
      'funding_enabled': 1,
      'can_raise_funding': 1,
      'paid_funding_enabled': 0,
      'offers_enabled': 1,
      'can_create_offers': 1,
      'paid_offers_enabled': 0,
    });
    expect(f.mayStartCampaign, isTrue);
    expect(f.mayCreateOffer, isTrue, reason: 'no blocking key means nothing is required');
    expect(f.offerCustomFieldsBlocking, isFalse);
  });

  test('each switch can close its own door', () {
    expect(_flags({'funding_enabled': 0, 'can_raise_funding': 1}).mayStartCampaign, isFalse);
    expect(_flags({'funding_enabled': 1, 'can_raise_funding': 0}).mayStartCampaign, isFalse);
    expect(_flags({'funding_enabled': 1, 'can_raise_funding': 1, 'paid_funding_enabled': 1}).mayStartCampaign, isFalse);
    expect(_flags({'offers_enabled': 0, 'can_create_offers': 1}).mayCreateOffer, isFalse);
    expect(_flags({'offers_enabled': 1, 'can_create_offers': 1, 'paid_offers_enabled': 1}).mayCreateOffer, isFalse);
    expect(_flags({'offers_enabled': 1, 'can_create_offers': 1, 'offer_custom_fields_blocking': 1}).mayCreateOffer,
        isFalse);
  });

  testWidgets('the campaign button is there only when the site allows it', (t) async {
    t.view.physicalSize = const Size(500, 1400);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);

    moduleFlagsReader = () async => _flags({'funding_enabled': 1, 'can_raise_funding': 1, 'paid_funding_enabled': 0});
    fundingRequest = (q) async => {
          'statusCode': 200,
          'body': {
            'status': 'success',
            'data': {'requests': <dynamic>[], 'paging': {'has_more': false}}
          }
        };
    await t.pumpWidget(const MaterialApp(home: FundingScreen()));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('funding_create')), findsOneWidget);

    moduleFlagsReader = () async => _flags({'funding_enabled': 1, 'can_raise_funding': 0});
    await t.pumpWidget(const MaterialApp(home: FundingScreen(key: ValueKey('second'))));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('funding_create')), findsNothing);
  });

  testWidgets('the offer button follows its own switches', (t) async {
    t.view.physicalSize = const Size(500, 1400);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);

    offersRequest = (q) async => {
          'statusCode': 200,
          'body': {
            'status': 'success',
            'data': <dynamic>[],
            'has_more': false
          }
        };
    moduleFlagsReader = () async => _flags({'offers_enabled': 1, 'can_create_offers': 1});
    await t.pumpWidget(const MaterialApp(home: OffersScreen()));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('offers_create')), findsOneWidget);

    moduleFlagsReader = () async => _flags({'offers_enabled': 1, 'can_create_offers': 1, 'offer_custom_fields_blocking': 1});
    await t.pumpWidget(const MaterialApp(home: OffersScreen(key: ValueKey('second'))));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('offers_create')), findsNothing,
        reason: 'a required custom field the app cannot fill closes the form');
  });

  testWidgets('the offer form offers the categories the site sent', (t) async {
    t.view.physicalSize = const Size(420, 2200);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
        home: OfferWriteScreen(categories: const [
      {'id': '9', 'name': 'هدايا العيد'},
    ])));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('ow-category')));
    await t.pumpAndSettle();
    expect(find.text('هدايا العيد'), findsWidgets);
    expect(find.text('الملابس والإكسسوارات'), findsNothing);
  });
}
