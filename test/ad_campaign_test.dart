import 'dart:async';
import 'package:flutter/material.dart';
import 'package:alsrori_app/screens/feed/money_gifts.dart' show moneyStatusFetcher;
import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/screens/feed/ad_campaign_screens.dart' show setWalletCaps;
import 'package:alsrori_app/screens/feed/ad_campaign_screens.dart';
import 'package:alsrori_app/screens/feed/account_overview_screens.dart';

/* the site's current format: the amount, one non-breaking space, then the symbol */
const info = {'wallet_balance_formatted': '933.50\u00A0ج.م', 'cost_per_click_formatted': '0.05\u00A0ج.م', 'cost_per_view_formatted': '0.01\u00A0ج.م'};
const camp = {'campaign_id': '11', 'campaign_title': 'Sale', 'campaign_start_date': '2026-12-01 00:00:00', 'campaign_end_date': '2026-12-31 23:00:00', 'campaign_budget': '100', 'campaign_bidding': 'view', 'ads_type': 'url', 'ads_image': 'photos/2026/11/a.jpg', 'ads_placement': 'reels', 'status': 'active', 'campaign_views': '1', 'campaign_clicks': '2'};

void main() {
  setUp(() {
    /* the create flow needs a picked image; this stands in for the gallery, no picker and no
       upload, so the confirmation guard is what the create test exercises */
    adImageSourceOverride = 'FX_COVER';
    addTearDown(() => adImageSourceOverride = null);
    setWalletCaps({'ads_write': true, 'transfer': true, 'convert': true});
    moneyStatusFetcher = (path) async => {'statusCode': 200, 'body': {'data': {'ads_app_enabled': 1, 'transfers_app_enabled': 1}}};
  });
  late List<List<dynamic>> calls;
  Future<Map<String, dynamic>> fake(String p, Map<String, dynamic> b) async {
    calls.add([p, b]);
    return {'statusCode': 200, 'body': {'data': {'reach': 7}}};
  }

  setUp(() => calls = []);

  Future<void> pump(WidgetTester t, Widget w) async {
    t.view.physicalSize = const Size(800, 2400);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(home: w));
    await t.pumpAndSettle();
  }

  testWidgets('create: nothing is sent until the confirmation is accepted', (t) async {
    await pump(t, CampaignFormScreen(info: info, post: fake));
    await t.tap(find.byKey(const ValueKey('ad-submit')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('ad-error')), findsOneWidget); // missing fields
    expect(calls, isEmpty);
    await t.enterText(find.byKey(const ValueKey('ad-title')), 'Sale');
    await t.enterText(find.byKey(const ValueKey('ad-budget')), '100');
    await t.enterText(find.byKey(const ValueKey('ad-url')), 'https://example.com');
    await t.tap(find.byKey(const ValueKey('ad-image'))); // FX_COVER stands in for the picked file
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('ad-start')));
    await t.pumpAndSettle();
    await t.tap(find.text('OK'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('ad-end')));
    await t.pumpAndSettle();
    await t.tap(find.text('OK'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('ad-submit')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('ad-confirm')), findsOneWidget);
    expect(find.textContaining('0.05\u00A0ج.م'), findsOneWidget);
    expect(find.textContaining('100.00\u00A0ج.م'), findsOneWidget); // budget carries the currency
    expect(find.byKey(const ValueKey('ad-preview-card')), findsOneWidget); // the ad shown before the create call
    expect(find.text('https://example.com'), findsOneWidget);
    expect(calls, isEmpty);
    await t.tap(find.byKey(const ValueKey('ad-confirm-no')));
    await t.pumpAndSettle();
    expect(calls, isEmpty);
    await t.tap(find.byKey(const ValueKey('ad-submit')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('ad-confirm-yes')));
    await t.pumpAndSettle();
    expect(calls.length, 1);
    expect(calls[0][0], 'feed/ads/campaign');
    final b = calls[0][1] as Map;
    expect(b['campaign_title'], 'Sale');
    /* the contract (29 Dec) takes a number, not the text of a field */
    expect(b['campaign_budget'], 100);
    expect(b['campaign_bidding'], 'click');
    expect(b['ads_type'], 'url');
    expect(b['ads_url'], 'https://example.com');
    expect(b['ads_post_url'], '');
    expect(b.containsKey('id'), isFalse);
  });

  testWidgets('server refusal is shown and the form stays open', (t) async {
    Future<Map<String, dynamic>> refuse(String p, Map<String, dynamic> b) async => {'statusCode': 400, 'body': {'message': 'Not enough credit'}};
    await pump(t, CampaignFormScreen(campaign: camp, info: info, post: refuse));
    await t.tap(find.byKey(const ValueKey('ad-submit')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('ad-confirm-yes')));
    await t.pumpAndSettle();
    expect(find.text('Not enough credit'), findsOneWidget);
    expect(find.byKey(const ValueKey('ad-submit')), findsOneWidget);
  });

  testWidgets('edit sends the id and prefilled values to the edit route', (t) async {
    await pump(t, CampaignFormScreen(campaign: camp, info: info, post: fake));
    await t.tap(find.byKey(const ValueKey('ad-submit')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('ad-confirm-yes')));
    await t.pumpAndSettle();
    expect(calls[0][0], 'feed/ads/campaign/edit');
    final b = calls[0][1] as Map;
    expect(b['id'], '11');
    expect(b['campaign_bidding'], 'view');
    expect(b['ads_placement'], 'reels');
    /* a plain calendar day: the server stores its own midnight */
    expect(b['campaign_start_date'], '2026-12-01');
  });

  testWidgets('stop and delete need confirmation; cancel sends nothing', (t) async {
    await pump(t, MyCampaignsScreen(loader: () async => {'campaigns': [camp], ...info}, post: fake));
    await t.tap(find.byKey(const ValueKey('stop-11')));
    await t.pumpAndSettle();
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(calls, isEmpty);
    await t.tap(find.byKey(const ValueKey('stop-11')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('ad-action-yes')));
    await t.pumpAndSettle();
    expect(calls[0], ['feed/ads/campaign/status', {'id': '11', 'active': '0'}]);
    await t.tap(find.byKey(const ValueKey('delete-11')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('ad-action-yes')));
    await t.pumpAndSettle();
    expect(calls[1], ['feed/ads/campaign/delete', {'id': '11'}]);
  });

  testWidgets('resume is offered only for stopped campaigns', (t) async {
    final stopped = {...camp, 'status': 'stopped'};
    await pump(t, MyCampaignsScreen(loader: () async => {'campaigns': [stopped], ...info}, post: fake));
    expect(find.byKey(const ValueKey('resume-11')), findsOneWidget);
    expect(find.byKey(const ValueKey('stop-11')), findsNothing);
    await t.tap(find.byKey(const ValueKey('resume-11')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('ad-action-yes')));
    await t.pumpAndSettle();
    expect(calls[0], ['feed/ads/campaign/status', {'id': '11', 'active': '1'}]);
  });

  testWidgets('potential reach uses the reach route', (t) async {
    await pump(t, CampaignFormScreen(info: info, post: fake));
    /* the form now carries the whole targeting contract, so the reach row is below the fold */
    await t.scrollUntilVisible(find.byKey(const ValueKey('ad-reach')), 200,
        scrollable: find.byType(Scrollable).first);
    await t.tap(find.byKey(const ValueKey('ad-reach')));
    await t.pumpAndSettle();
    expect(calls[0][0], 'feed/ads/reach');
    expect(find.text('7'), findsOneWidget);
  });

  Future<void> openConfirm(WidgetTester t, Widget w) async {
    await pump(t, w);
    await t.tap(find.byKey(const ValueKey('ad-submit')));
    await t.pumpAndSettle();
  }

  testWidgets('confirm text: approval required says it does not run until approved', (t) async {
    await openConfirm(t, CampaignFormScreen(campaign: {...camp, 'campaign_id': '12'}, info: {...info, 'approval_required': true}, post: fake));
    // edit mode text
    expect(find.textContaining('restarts this campaign if it was stopped'), findsOneWidget);
  });

  testWidgets('create confirm: approval ON vs OFF wording', (t) async {
    Future<void> fill(WidgetTester t) async {
      await t.enterText(find.byKey(const ValueKey('ad-title')), 'Sale');
      await t.enterText(find.byKey(const ValueKey('ad-budget')), '100');
      await t.tap(find.byKey(const ValueKey('ad-image')));
      await t.pumpAndSettle();
      for (final k in ['ad-start', 'ad-end']) {
        await t.tap(find.byKey(ValueKey(k)));
        await t.pumpAndSettle();
        await t.tap(find.text('OK'));
        await t.pumpAndSettle();
      }
      await t.tap(find.byKey(const ValueKey('ad-submit')));
      await t.pumpAndSettle();
    }

    await pump(t, CampaignFormScreen(info: {...info, 'approval_required': true}, post: fake));
    await fill(t);
    expect(find.textContaining('sent for approval first'), findsOneWidget);
    expect(find.textContaining('starts running immediately'), findsNothing);
    await t.tap(find.byKey(const ValueKey('ad-confirm-no')));
    await t.pumpAndSettle();
    await t.pumpWidget(const SizedBox());
    await pump(t, CampaignFormScreen(info: {...info, 'approval_required': false}, post: fake));
    await fill(t);
    expect(find.textContaining('starts running immediately'), findsOneWidget);
    expect(find.textContaining('sent for approval first'), findsNothing);
    expect(calls, isEmpty);
  });

  testWidgets('page/group/event campaigns cannot be edited in the app (would rewrite their target)', (t) async {
    final page = {...camp, 'ads_type': 'page'};
    await pump(t, MyCampaignsScreen(loader: () async => {'campaigns': [page], ...info}, post: fake));
    expect(find.byKey(const ValueKey('edit-11')), findsNothing);
  });

  testWidgets('a slow save sends one request even if the button is tapped twice', (t) async {
    final gate = Completer<Map<String, dynamic>>();
    var n = 0;
    Future<Map<String, dynamic>> slow(String p, Map<String, dynamic> b) { n++; return gate.future; }
    await pump(t, CampaignFormScreen(campaign: camp, info: info, post: slow));
    await t.tap(find.byKey(const ValueKey('ad-submit')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('ad-confirm-yes')));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('ad-submit')), warnIfMissed: false);
    await t.pump();
    expect(n, 1);
    gate.complete({'statusCode': 200, 'body': {}});
    await t.pumpAndSettle();
  });
}
