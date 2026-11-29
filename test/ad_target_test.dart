import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/widgets/ad_card.dart';
import 'package:alsrori_app/widgets/full_screen_ad.dart';

// Shape returned by GET /feed/ads/placement.
const real = {'campaign_id': 11, 'ads_type': 'url', 'advertiser_name': 'Shop', 'title': 'Sale', 'description': 'Half price', 'image': '', 'video': '', 'url': 'https://example.com/x'};
const noUrl = {'campaign_id': 12, 'ads_type': 'post', 'advertiser_name': 'Shop', 'title': 'Hello', 'description': 'Body', 'image': '', 'video': '', 'url': ''};

void main() {
  test('body and cta come from the real payload fields', () {
    expect(adBody(real), 'Half price');
    expect(adBody({'text': 'T', 'description': 'D'}), 'T');
    expect(adCta(noUrl), '');
  });

  testWidgets('card shows description and a button only when a target exists', (t) async {
    await t.pumpWidget(MaterialApp(home: Scaffold(body: AdCard(ad: real, onTap: () {}))));
    expect(find.text('Half price'), findsOneWidget);
    expect(find.byKey(const Key('ad_cta')), findsOneWidget);
    await t.pumpWidget(MaterialApp(home: Scaffold(body: AdCard(ad: noUrl))));
    expect(find.text('Body'), findsOneWidget);
    expect(find.byKey(const Key('ad_cta')), findsNothing);
  });

  testWidgets('full-screen ad button follows the same rule and calls the tap', (t) async {
    var n = 0;
    await t.pumpWidget(MaterialApp(home: Scaffold(body: FullScreenAd(ad: real, onTap: () => n++))));
    await t.tap(find.byKey(const Key('ad_cta')));
    expect(n, 1);
    await t.pumpWidget(MaterialApp(home: Scaffold(body: FullScreenAd(ad: noUrl))));
    expect(find.byKey(const Key('ad_cta')), findsNothing);
  });

  test('non-http targets are never opened', () async {
    expect(await openAdTarget({'url': 'javascript:alert(1)'}), false);
    expect(await openAdTarget({'url': ''}), false);
  });
}
