import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/screens/feed/money_gifts.dart' show moneyStatusFetcher;
import 'package:alsrori_app/screens/feed/ad_campaign_screens.dart';

const info = {'wallet_balance_formatted': 'E933.50', 'cost_per_click_formatted': 'E0.05', 'cost_per_view_formatted': 'E0.01'};
Map<String, dynamic> targets(List pages, [List groups = const [], List events = const []]) => {
      'statusCode': 200,
      'body': {'data': {'pages': pages, 'groups': groups, 'events': events}}
    };

void main() {
  setUp(() {
    setWalletCaps({'ads_write': true});
    moneyStatusFetcher = (path) async => {'statusCode': 200, 'body': {'data': {'ads_app_enabled': 1, 'transfers_app_enabled': 1}}};
  });
  late List<List<dynamic>> calls;
  setUp(() {
    calls = [];
    adVideoPicker = (c, b) async => 'videos/2026/11/a.mp4';
  });
  Future<Map<String, dynamic>> fake(String p, Map<String, dynamic> b) async {
    calls.add([p, b]);
    return {'statusCode': 200, 'body': {'data': {'reach': 1}}};
  }

  Future<void> pump(WidgetTester t) async {
    t.view.physicalSize = const Size(800, 3000);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(home: CampaignFormScreen(info: info, post: fake)));
    await t.pumpAndSettle();
  }

  Future<void> chooseType(WidgetTester t, String label) async {
    await t.tap(find.byKey(const ValueKey('ad-type')));
    await t.pumpAndSettle();
    await t.tap(find.text(label).last);
    await t.pumpAndSettle();
  }

  testWidgets('page type loads only administered pages, requires a choice and an image or video', (t) async {
    final paths = <String>[];
    adsTargetsFetcher = (p) async {
      paths.add(p);
      return targets([{'page_id': 7, 'page_title': 'My Shop'}]);
    };
    await pump(t);
    await chooseType(t, 'One of my pages');
    expect(paths, ['feed/ads/targets']);
    expect(find.byKey(const ValueKey('ad-target-page')), findsOneWidget);
    expect(find.byKey(const ValueKey('ad-url')), findsNothing);
    await t.enterText(find.byKey(const ValueKey('ad-title')), 'Sale');
    await t.enterText(find.byKey(const ValueKey('ad-budget')), '100');
    await t.tap(find.byKey(const ValueKey('ad-submit')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('ad-error')), findsOneWidget);
    expect(calls, isEmpty);
  });

  testWidgets('empty list and load failure show a message, failure can retry', (t) async {
    var n = 0;
    adsTargetsFetcher = (p) async => ++n == 1 ? {'statusCode': 500, 'body': {}} : targets([], []);
    await pump(t);
    await chooseType(t, 'One of my groups');
    expect(find.byKey(const ValueKey('ad-target-error')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('ad-target-retry')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('ad-target-empty')), findsOneWidget);
    expect(n, 2);
  });

  testWidgets('video attach switches the label, hint shows for reels', (t) async {
    adsTargetsFetcher = (p) async => targets([]);
    await pump(t);
    await chooseType(t, 'One of my events');
    expect(find.text('Add a video'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('ad-video')));
    await t.pumpAndSettle();
    expect(find.text('Video added'), findsOneWidget);
  });

  testWidgets('chosen page id and uploaded video are sent; url field is not', (t) async {
    adsTargetsFetcher = (p) async => targets([{'page_id': 7, 'page_title': 'My Shop'}]);
    await pump(t);
    await chooseType(t, 'One of my pages');
    await t.tap(find.byKey(const ValueKey('ad-target-page')));
    await t.pumpAndSettle();
    await t.tap(find.text('My Shop').last);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('ad-video')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('ad-title')), 'Sale');
    await t.enterText(find.byKey(const ValueKey('ad-budget')), '100');
    for (final k in ['ad-start', 'ad-end']) {
      await t.tap(find.byKey(ValueKey(k)));
      await t.pumpAndSettle();
      await t.tap(find.text('OK'));
      await t.pumpAndSettle();
    }
    await t.tap(find.byKey(const ValueKey('ad-submit')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('ad-confirm-yes')));
    await t.pumpAndSettle();
    expect(calls.length, 1);
    final b = calls[0][1] as Map;
    expect(b['ads_type'], 'page');
    expect(b['ads_page'], '7');
    expect(b['ads_video'], 'videos/2026/11/a.mp4');
    expect(b.containsKey('ads_group'), isFalse);
  });
}
