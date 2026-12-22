import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/ads_api.dart';

/// The ads module reads the site's answers; these tests pin the reading, not the site.
void main() {
  group('adsData', () {
    test('a 200 answer hands back its data map', () {
      final d = adsData({
        'statusCode': 200,
        'body': {
          'status': 'success',
          'data': {'campaigns': <dynamic>[]}
        }
      });
      expect(d['campaigns'], isEmpty);
    });

    test('401 is a session problem, not a retry', () {
      expect(
        () => adsData({
          'statusCode': 401,
          'body': {'status': 'error', 'message': 'الجلسة منتهية'}
        }),
        throwsA(isA<AdsException>()
            .having((e) => e.kind, 'kind', AdsErrorKind.session)
            .having((e) => e.message, 'message', 'الجلسة منتهية')
            .having((e) => e.canRetry, 'canRetry', false)),
      );
    });

    test('404 reads as "not available" and is never offered a retry', () {
      final e = () {
        try {
          adsData({
            'statusCode': 404,
            'body': {'status': 'error', 'message': 'الحملة غير موجودة'}
          });
        } on AdsException catch (x) {
          return x;
        }
      }();
      expect(e!.kind, AdsErrorKind.notFound);
      expect(e.canRetry, false);
    });

    test('400 keeps the site message word for word', () {
      expect(
        () => adsData({
          'statusCode': 400,
          'body': {'status': 'error', 'message': 'الميزانية أقل من الحد الأدنى'}
        }),
        throwsA(isA<AdsException>()
            .having((e) => e.kind, 'kind', AdsErrorKind.validation)
            .having((e) => e.message, 'message', 'الميزانية أقل من الحد الأدنى')),
      );
    });

    test('500 may be tried again', () {
      final e = () {
        try {
          adsData({'statusCode': 500, 'body': <String, dynamic>{}});
        } on AdsException catch (x) {
          return x;
        }
      }();
      expect(e!.kind, AdsErrorKind.server);
      expect(e.canRetry, true);
    });
  });

  group('adsValue', () {
    test('prefers the site formatted string over the raw number', () {
      expect(adsValue({'budget': 250, 'budget_formatted': '250.00 ج.م'}, 'budget'), '250.00 ج.م');
    });

    test('falls back to the raw number when there is no formatted one', () {
      expect(adsValue({'budget': 250}, 'budget'), '250');
    });

    test('is empty when neither is there, so the screen shows a dash', () {
      expect(adsValue(<String, dynamic>{}, 'budget'), '');
    });
  });

  group('campaigns answer', () {
    final data = <String, dynamic>{
      'campaigns': [
        {'campaign_id': 11, 'title': 'حملة', 'status': 'active', 'budget': 500, 'budget_formatted': '500.00 ج.م', 'views': 120, 'clicks': 4},
        {'campaign_id': 12, 'title': 'أخرى', 'status': 'declined', 'decline_reason': 'الصورة غير مناسبة'},
      ],
      'pricing': {
        'per_click': 1.5,
        'per_view': 0.02,
        'min_budget': 100,
        'wallet_balance': 900,
        'wallet_enabled': true,
        'approval_required': true,
        'hold_enabled': true,
        'objectives': ['reach', 'traffic'],
        'placements': ['newsfeed', 'stories'],
      },
    };

    test('reads every campaign and the pricing block', () {
      final r = AdsCampaigns.parse(data);
      expect(r.campaigns.length, 2);
      expect(adsStatusOf(r.campaigns[0]), 'active');
      expect(adsStatusOf(r.campaigns[1]), 'declined');
      expect(r.campaigns[1]['decline_reason'], 'الصورة غير مناسبة');
      expect(r.pricing.minBudget, 100);
      expect(r.pricing.approvalRequired, true);
      expect(r.pricing.holdEnabled, true);
      expect(r.pricing.walletFormatted, '900');
      expect(r.pricing.objectives, ['reach', 'traffic']);
    });

    test('an unknown status is not invented into one of the five', () {
      expect(adsStatusOf({'status': 'stopped'}), 'stopped');
      expect(adsStatusOf({'active': 1}), 'active');
    });
  });

  group('dashboard and days', () {
    test('the series carries the site pct, not a computed share', () {
      final d = AdsDashboard.parse({
        'dashboard': {
          'campaigns': <dynamic>[],
          'series': [
            {'day': '2026-12-20', 'label': '20', 'impressions': 10, 'clicks': 1, 'spend': 3, 'spend_formatted': '3.00 ج.م', 'pct': 25},
            {'day': '2026-12-21', 'label': '21', 'impressions': 40, 'clicks': 2, 'spend': 12, 'spend_formatted': '12.00 ج.م', 'pct': 100},
          ],
          'today': 12,
          'yesterday': 3,
          'data_days': 2,
          'window_days': 14,
        }
      });
      expect(d.series.length, 2);
      expect(d.series[1].pct, 100);
      expect(d.series[0].spend, '3.00 ج.م');
      expect(d.dataDays, 2);
      expect(d.windowDays, 14);
    });

    test('a campaign detail keeps the campaign and its rows apart', () {
      final d = AdsCampaignDetail.parse({
        'campaign': {'campaign_id': 7, 'title': 'x', 'status': 'paused'},
        'days': [
          {'day': '2026-12-21', 'impressions': 5, 'clicks': 0, 'spend': 0}
        ],
      });
      expect(d.campaign['campaign_id'], 7);
      expect(adsStatusOf(d.campaign), 'paused');
      expect(d.days.single.impressions, '5');
    });
  });

  group('site clock', () {
    test('stamps the site wall clock as YYYY-MM-DD HH:MM:SS in Cairo time', () {
      // 2026-12-22 12:34:56 UTC is 14:34:56 in Cairo (UTC+2, no daylight saving).
      expect(adsSiteNow(now: DateTime.utc(2026, 12, 22, 12, 34, 56)), '2026-12-22 14:34:56');
    });

    test('date only keeps the day of a site stamp', () {
      expect(adsDateOnly('2026-12-22 14:34:56'), '2026-12-22');
    });
  });
}
