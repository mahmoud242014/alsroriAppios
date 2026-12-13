import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/feed/ad_campaign_detail_screen.dart';

Map<String, dynamic> _campaign({String status = 'active'}) => {
      'campaign_id': 77,
      'campaign_title': 'Weekend sale',
      'campaign_start_date': '2026-12-01',
      'campaign_end_date': '2026-12-20',
      'campaign_budget': 100,
      'campaign_spend': 25,
      'campaign_budget_formatted': 'ج100.00',
      'campaign_spend_formatted': 'ج25.00',
      'campaign_views': 200,
      'campaign_clicks': 10,
      'status': status,
      'ads_type': 'url',
      'ads_url': 'https://example.com/sale',
      'ads_placement': 'feed',
      'campaign_bidding': 'click',
    };

/// No localisation wrapper: with no delegate installed `tr()` returns its key, so these tests stay
/// about the screen and never depend on how translations load in a test process.
Widget _app(Widget child) => MaterialApp(home: child);

/// A few real frames, so an awaited loader has completed before the assertions look.
Future<void> _pumpAll(WidgetTester t) async {
  for (var k = 0; k < 12 || find.byType(CircularProgressIndicator).evaluate().isNotEmpty; k++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await t.pump(const Duration(milliseconds: 50));
  }
  await t.pump(const Duration(milliseconds: 50));
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized();
  });

  testWidgets('a campaign already in hand is drawn without a request', (t) async {
    var calls = 0;
    await t.pumpWidget(_app(AdCampaignScreen(
      campaignId: '77',
      campaign: _campaign(),
      loader: () async {
        calls++;
        return {'campaigns': []};
      },
    )));
    await _pumpAll(t);
    expect(calls, 0);
    expect(find.byKey(const ValueKey('campaign-detail')), findsOneWidget);
    expect(find.text('Weekend sale'), findsWidgets);
    expect(find.byKey(const ValueKey('campaign-spent')), findsOneWidget);
    expect(find.byKey(const ValueKey('campaign-rate')), findsOneWidget);
    /* 10 clicks over 200 views */
    expect(find.text('5.0%'), findsOneWidget);
  });

  testWidgets('a failed load offers a retry, and the retry draws the campaign', (t) async {
    var attempt = 0;
    await t.pumpWidget(_app(AdCampaignScreen(
      campaignId: '77',
      loader: () async {
        attempt++;
        if (attempt == 1) return null;
        return {'campaigns': [_campaign()]};
      },
    )));
    await _pumpAll(t);
    expect(find.byKey(const ValueKey('campaign-retry')), findsOneWidget);

    await t.tap(find.text('Try again'));
    await _pumpAll(t);
    expect(find.byKey(const ValueKey('campaign-detail')), findsOneWidget);
    expect(find.text('Weekend sale'), findsWidgets);
  });

  testWidgets('a campaign that is no longer in the list says so instead of showing blanks', (t) async {
    await t.pumpWidget(_app(AdCampaignScreen(
      campaignId: '99',
      loader: () async => {'campaigns': [_campaign()]},
    )));
    await _pumpAll(t);
    expect(find.byKey(const ValueKey('campaign-gone')), findsOneWidget);
  });
}
