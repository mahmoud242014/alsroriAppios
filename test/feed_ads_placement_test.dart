import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_image_mock/network_image_mock.dart';

import 'package:alsrori_app/providers/feed_provider.dart';
import 'package:alsrori_app/utilities/ad_billing.dart';
import 'package:alsrori_app/widgets/ad_card.dart';

/// The home feed must actually ask the server for its ads.
///
/// A campaign created with placement "everywhere" only ever appeared in stories, because the
/// newsfeed placement was compiled out by default and the feed never sent a request. These tests
/// pin the request and the impression billing that makes the placement safe to leave on.
void main() {
  late List<String> places;
  late List<Map<String, dynamic>> impressions;
  late List<Map<String, dynamic>> clicks;

  setUp(() {
    places = [];
    impressions = [];
    clicks = [];
    adsFeedLive = true;
    placementAdFetcher = (place) async {
      places.add(place);
      return {
        'statusCode': 200,
        'body': {
          'data': [
            {'campaign_id': 12, 'title': 'Offer', 'description': 'text', 'image': '', 'url': ''},
          ],
        },
      };
    };
    adImpressionSender = (body) async {
      impressions.add(body);
      return {'statusCode': 200};
    };
    adClickSender = (body) async {
      clicks.add(body);
      return {'statusCode': 200};
    };
  });

  tearDown(() {
    adsFeedLive = true;
    placementAdFetcher = (place) => throw StateError('not stubbed');
    adImpressionSender = (body) => throw StateError('not stubbed');
    adClickSender = (body) => throw StateError('not stubbed');
  });

  Future<void> settle(ProviderContainer c) async {
    await Future<void>.delayed(const Duration(milliseconds: 20));
    c.read(feedAdsProvider);
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }

  test('the newsfeed placement is on in a build that passes no dart-define', () {
    /* the regression this guards: ADS_FEED_LIVE defaulted to false, so the shipped app never asked
       for newsfeed ads and a campaign set to "everywhere" only appeared in stories */
    expect(adsFeedLiveDefault, isTrue);
  });

  test('the newsfeed placement asks the server with place=newsfeed', () async {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    c.listen(feedAdsProvider, (_, __) {});
    await settle(c);
    expect(places, contains('newsfeed'));
    expect(c.read(feedAdsProvider).single['campaign_id'].toString(), '12');
  });

  test('stories and reels ask for their own placement', () async {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    c.listen(storiesAdsProvider, (_, __) {});
    c.listen(reelsAdsProvider, (_, __) {});
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(places, containsAll(<String>['stories', 'reels']));
    expect(places, isNot(contains('newsfeed')));
  });

  test('a build with the newsfeed placement off sends no request at all', () async {
    adsFeedLive = false;
    final c = ProviderContainer();
    addTearDown(c.dispose);
    c.listen(feedAdsProvider, (_, __) {});
    await settle(c);
    expect(places, isEmpty);
    expect(c.read(feedAdsProvider), isEmpty);
  });

  testWidgets('a displayed feed ad card bills one impression with placement newsfeed', (t) async {
    await mockNetworkImagesFor(() async {
      await t.pumpWidget(const ProviderScope(
        child: MaterialApp(
          home: Scaffold(body: AdCard(ad: {'campaign_id': 12, 'title': 'Offer', 'image': '', 'url': ''})),
        ),
      ));
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
      expect(impressions.length, 1);
      expect(impressions.single['campaign_id'].toString(), '12');
      expect(impressions.single['placement'], 'newsfeed');
      expect((impressions.single['event_id'] as String).length, greaterThanOrEqualTo(8));
      /* a rebuild must not bill a second view */
      await t.pumpWidget(const ProviderScope(
        child: MaterialApp(
          home: Scaffold(body: AdCard(ad: {'campaign_id': 12, 'title': 'Offer', 'image': '', 'url': ''})),
        ),
      ));
      await t.pump();
      expect(impressions.length, 1);
    });
  });

  testWidgets('a feed ad with no campaign id bills nothing', (t) async {
    await mockNetworkImagesFor(() async {
      await t.pumpWidget(const ProviderScope(
        child: MaterialApp(home: Scaffold(body: AdCard(ad: {'title': 'Fixture', 'image': ''}))),
      ));
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
      expect(impressions, isEmpty);
    });
  });

  testWidgets('tapping a feed ad bills one click and opens the target', (t) async {
    var opened = 0;
    await mockNetworkImagesFor(() async {
      await t.pumpWidget(ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: AdCard(
              ad: const {'campaign_id': 12, 'title': 'Offer', 'image': '', 'url': 'https://alsrori.com/x'},
              onTap: () => opened++,
            ),
          ),
        ),
      ));
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
      await t.tap(find.byKey(const Key('ad_cta')));
      await t.pump();
      expect(opened, 1);
      expect(clicks.length, 1);
      expect(clicks.single['campaign_id'].toString(), '12');
    });
  });
}
