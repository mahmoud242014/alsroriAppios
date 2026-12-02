import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/utilities/ad_billing.dart';
import 'package:alsrori_app/widgets/full_screen_ad.dart';

Map ad() => {'id': 'campaign-7', 'campaign_id': 7, 'advertiser_name': 'Shop', 'title': 'Sale', 'text': 'Big', 'image': '', 'video': '', 'url': '', 'cta': ''};

void main() {
  late List<Map<String, dynamic>> impressions;
  late List<Map<String, dynamic>> clicks;

  setUp(() {
    impressions = [];
    clicks = [];
    adImpressionSender = (body) async {
      impressions.add(Map<String, dynamic>.from(body));
      return {'statusCode': 200, 'body': {'status': 'success', 'charged': true}};
    };
    adClickSender = (body) async {
      clicks.add(Map<String, dynamic>.from(body));
      return {'statusCode': 200, 'body': {'status': 'success', 'charged': true}};
    };
  });

  Future<void> pumpAd(WidgetTester t, {required bool active, String? placement, Map? theAd, VoidCallback? onTap}) async {
    t.view.physicalSize = const Size(720, 1600);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      home: FullScreenAd(ad: theAd ?? ad(), active: active, placement: placement, onTap: onTap),
    ));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
  }

  final idRe = RegExp(r'^[A-Za-z0-9_-]{8,64}$');

  testWidgets('an active stories ad bills exactly one impression with a valid event id', (t) async {
    await pumpAd(t, active: true, placement: 'stories');
    expect(impressions.length, 1);
    expect(impressions[0]['campaign_id'], '7');
    expect(impressions[0]['placement'], 'stories');
    expect(impressions[0]['event_id'], matches(idRe));
    await t.pump(const Duration(seconds: 3));
    expect(impressions.length, 1, reason: 'one impression per display, never resent');
  });

  testWidgets('an off-screen ad bills nothing until it becomes visible, then once', (t) async {
    await pumpAd(t, active: false, placement: 'reels');
    expect(impressions, isEmpty, reason: 'not actually visible: no billing');
    await t.pumpWidget(MaterialApp(home: FullScreenAd(ad: ad(), active: true, placement: 'reels')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(impressions.length, 1);
    expect(impressions[0]['placement'], 'reels');
  });

  testWidgets('a CTA tap bills one click with a fresh event id, before the tap handler', (t) async {
    var tapped = false;
    await pumpAd(t, active: true, placement: 'stories', theAd: {...ad(), 'cta': 'Learn more', 'url': 'https://x.co'}, onTap: () => tapped = true);
    await t.tap(find.byKey(const Key('ad_cta')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(clicks.length, 1);
    expect(clicks[0]['campaign_id'], '7');
    expect(clicks[0].containsKey('placement'), isFalse, reason: 'the click route takes campaign_id and event_id only');
    expect(clicks[0]['event_id'], matches(idRe));
    expect(clicks[0]['event_id'], isNot(impressions[0]['event_id']), reason: 'every event gets its own id');
    expect(tapped, isTrue, reason: 'billing never blocks the tap itself');
  });

  testWidgets('no placement or no campaign id bills nothing (fixtures, previews)', (t) async {
    await pumpAd(t, active: true);
    await pumpAd(t, active: true, placement: 'stories', theAd: {'id': 'fixture-1', 'advertiser_name': 'x', 'title': 't', 'text': '', 'image': '', 'video': '', 'url': ''});
    expect(impressions, isEmpty);
    expect(clicks, isEmpty);
  });

  testWidgets('a failed impression send is not retried with a new event id', (t) async {
    var attempts = 0;
    adImpressionSender = (body) async {
      attempts++;
      throw Exception('network down');
    };
    await pumpAd(t, active: true, placement: 'reels');
    await t.pump(const Duration(seconds: 3));
    expect(attempts, 1, reason: 'fire and forget: one attempt, no regeneration');
  });
}
