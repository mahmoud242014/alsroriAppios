import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/screens/feed/money_gifts.dart' show moneyStatusFetcher;
import 'package:alsrori_app/screens/feed/ad_campaign_screens.dart';

/// The ads switch is the server flag read fresh (feed/money/status ads_app_enabled).
/// Off or unreadable means closed: the form says so and nothing is sent.
void main() {
  late List<String> sent;
  Future<Map<String, dynamic>> fakePost(String p, Map<String, dynamic> b) async {
    sent.add(p);
    return {'statusCode': 200, 'body': {'data': {}}};
  }

  Future<void> open(WidgetTester t) async {
    sent = [];
    t.view.physicalSize = const Size(800, 3000);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(home: CampaignFormScreen(info: const {}, post: fakePost)));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.byKey(const ValueKey('ad-submit')), 300, scrollable: find.byType(Scrollable).first);
    await t.tap(find.byKey(const ValueKey('ad-submit')));
    await t.pumpAndSettle();
  }

  testWidgets('ads switch off closes campaign saving', (t) async {
    moneyStatusFetcher = (p) async => {'statusCode': 200, 'body': {'data': {'ads_app_enabled': 0}}};
    await open(t);
    expect(find.byKey(const ValueKey('unavailable-dialog')), findsOneWidget);
    expect(sent, isEmpty);
    expect(find.byKey(const ValueKey('ad-confirm')), findsNothing);
  });

  testWidgets('unreadable ads status counts as closed', (t) async {
    moneyStatusFetcher = (p) async => throw Exception('offline');
    await open(t);
    expect(find.byKey(const ValueKey('unavailable-dialog')), findsOneWidget);
    expect(sent, isEmpty);
  });

  testWidgets('ads switch on does not show the unavailable dialog', (t) async {
    moneyStatusFetcher = (p) async => {'statusCode': 200, 'body': {'data': {'ads_app_enabled': 1}}};
    await open(t);
    expect(find.byKey(const ValueKey('unavailable-dialog')), findsNothing);
    expect(find.byKey(const ValueKey('ad-error')), findsOneWidget); // empty form: validation, still nothing sent
    expect(sent, isEmpty);
  });
}
