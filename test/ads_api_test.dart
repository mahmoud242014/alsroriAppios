import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/ads_api.dart';
import 'package:alsrori_app/utilities/ads_countries.dart';

/// These tests read the site's own answers, saved as files, and push them through the same parsing
/// the screens use. They are the guard against the contract moving: a renamed key, a number that
/// turns into a string, or a list that changes direction fails here instead of showing an empty
/// screen on someone's phone.
///
/// The files under test/fixtures are the site's answers with the live account's money and domains
/// replaced; the keys, types and shapes are untouched.
Map<String, dynamic> _fixture(String name) =>
    Map<String, dynamic>.from(jsonDecode(File('test/fixtures/$name').readAsStringSync()) as Map);

Map<String, dynamic> _answer(Map<String, dynamic> fixture) => {
      'statusCode': 200,
      'body': fixture,
    };

void main() {
  group('GET ads/campaigns', () {
    late Map<String, dynamic> data;
    setUp(() => data = adsData(_answer(_fixture('ads_campaigns.json'))));

    test('the answer carries campaigns, pricing and the wallet line at its top level', () {
      expect(data['campaigns'], isA<List>());
      expect(data['pricing'], isA<Map>());
      expect(data['wallet_balance_formatted'], isA<String>(),
          reason: 'the formatted wallet line lives on data, not inside pricing');
      expect((data['pricing'] as Map)['wallet_balance_formatted'], isA<String>(),
          reason: 'the site prints it in both places; the screen reads the top level first and this '
              'one is the fallback');
    });

    test('a campaign reads with every key the screens use', () {
      final c = AdsCampaigns.parse(data).campaigns.single;
      for (final key in const [
        'campaign_id', 'title', 'status', 'objective', 'bidding', 'placement', 'ads_type',
        'start_date', 'end_date', 'budget', 'budget_formatted', 'spend', 'spend_formatted',
        'remaining', 'hold', 'hold_formatted', 'today_spend', 'daily_budget', 'daily_limit',
        'daily_pct', 'can_serve_today', 'unit_price', 'cpm', 'views', 'clicks', 'ctr',
      ]) {
        expect(c.containsKey(key), isTrue, reason: 'missing key $key');
      }
      expect(c['creative'], isA<Map>());
      expect(c['target'], isA<Map>());
      expect(c['audience'], isA<Map>());
      expect((c['audience'] as Map)['countries'], isA<List>(), reason: 'country ids arrive as a list of strings');
      expect((c['audience'] as Map)['countries'], contains('62'));
      expect(c['budget'], isA<num>(), reason: 'budget is a number, not a string');
      expect(c['campaign_id'], isA<num>());
      expect(c['views'], isA<num>());
      expect(c['ctr'], isA<num>());
    });

    test('the wallet line is read from the top level and keeps the site formatting', () {
      final pricing = AdsCampaigns.parse(data).pricing;
      expect(pricing.walletFormatted, isNotEmpty);
      expect(pricing.walletFormatted.contains('\u00a0'), isTrue, reason: 'the site prints a non-breaking space before the symbol');
      expect(pricing.minBudget, isA<num>());
      expect(pricing.objectives, contains('traffic'));
      expect(pricing.placements, contains('newsfeed'));
      expect(pricing.relationships, isNotEmpty);
      expect(pricing.symbol, isNotEmpty);
    });

    test('available to spend is hold when the site holds money, and budget minus spend otherwise', () {
      final c = AdsCampaigns.parse(data).campaigns.single;
      expect(adsAvailable(c), adsValue(c, 'hold'), reason: 'hold > 0 wins');

      final legacy = <String, dynamic>{'budget': 10, 'spend': 4, 'hold': 0};
      expect(adsAvailable(legacy), '6.00', reason: 'a campaign from before holds existed');
    });

    test('the five states are recognised, ended included', () {
      expect(adsStatusOf({'status': 'ended'}), 'ended');
      expect(adsStatusLabel('ended'), isNotEmpty);
      for (final s in adsStatuses) {
        expect(adsStatusLabel(s), isNotEmpty);
      }
    });
  });

  group('GET ads/dashboard', () {
    late AdsDashboard d;
    setUp(() => d = AdsDashboard.parse(adsData(_answer(_fixture('ads_dashboard.json')))));

    test('today and yesterday are objects, and their spend comes formatted', () {
      final data = adsData(_answer(_fixture('ads_dashboard.json')));
      final dash = data['dashboard'] as Map;
      expect(dash['today'], isA<Map>());
      expect(dash['yesterday'], isA<Map>());
      expect(d.todaySpend, isNotEmpty);
      expect(d.yesterdaySpend, isNotEmpty);
      expect(d.todaySpend.contains('\u00a0'), isTrue);
    });

    test('best is a campaign object and worst can be null', () {
      expect(d.bestTitle, isNotEmpty);
      expect(d.bestUnits, isNotEmpty);
      expect(d.worst, isEmpty);
    });

    test('the series runs oldest to newest and carries the site pct', () {
      final days = d.series;
      expect(days.length, greaterThan(1));
      expect(days.first.day.compareTo(days.last.day) < 0, isTrue,
          reason: 'the dashboard series is already in time order');
      expect(days.any((e) => e.pct > 0), isTrue);
      expect(days.first.spendWith(d.series.first.spend.isEmpty ? '' : '\u00a0ج.م'), isNotEmpty);
      expect(d.dataDays, greaterThan(0));
      expect(d.windowDays, greaterThan(0));
    });

    test('the dashboard campaign rows use their own campaign_ prefixed keys', () {
      final data = adsData(_answer(_fixture('ads_dashboard.json')));
      final rows = ((data['dashboard'] as Map)['campaigns'] as List).cast<Map>();
      final row = Map<String, dynamic>.from(rows.first);
      expect(row['campaign_title'], isA<String>());
      expect(row.containsKey('title'), isFalse, reason: 'the dashboard does not send the plain key');
      expect(row['campaign_hold'], isA<num>());
      expect(row['campaign_is_active'], isA<bool>());
    });
  });

  group('GET ads/campaign', () {
    late AdsCampaignDetail detail;
    setUp(() => detail = AdsCampaignDetail.parse(adsData(_answer(_fixture('ads_campaign.json')))));

    test('the campaign carries potential_reach, which the list answer does not', () {
      expect(detail.campaign['potential_reach'], isA<num>());
      expect(detail.campaign['status'], isA<String>());
    });

    test('days arrive newest first, so a chart has to turn them round', () {
      final days = detail.days;
      expect(days.length, greaterThan(1));
      expect(days.first.day.compareTo(days.last.day) > 0, isTrue,
          reason: 'ads/campaign answers the newest day first');
      expect(days.first.label, isNotEmpty);
      expect(days.first.impressions, isNotEmpty);
      expect(days.first.spendWith('\u00a0ج.م'), isNotEmpty);
    });
  });

  group('GET app/countries', () {
    test('ids stay strings, disabled rows are dropped and the site order is kept', () async {
      adsCountriesFetcher = (path) async => {
            'statusCode': 200,
            'body': {
              'status': 'success',
              'data': [
                {'country_id': '62', 'country_name': 'Egypt', 'country_name_ar': 'مصر', 'enabled': '1', 'country_order': '2'},
                {'country_id': '1', 'country_name': 'Afghanistan', 'enabled': '1', 'country_order': '1'},
                {'country_id': '9', 'country_name': 'Off', 'enabled': '0', 'country_order': '0'},
              ]
            }
          };
      final list = await fetchAdsCountries();
      expect(list.length, 2);
      expect(list.first.id, '1');
      expect(list.last.id, '62');
      expect(list.last.id, isA<String>());
      expect(list.last.label(true), 'مصر');
      expect(list.last.label(false), 'Egypt');
    });
  });
}
