import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/ads_api.dart';

/// The body the create form sends, compared with the body the site has already accepted.
///
/// The reference below is the body that created campaign #44 on the test account: the wallet went
/// 9.00 -> 8.95, `held: 0.05`, and the delete returned 0.05. If the form starts sending something
/// else - a UTC date, a string budget, a boolean flag, a full URL where a path belongs - this test
/// fails before a campaign is created with the wrong start time or is refused outright.
void main() {
  const reference = <String, dynamic>{
    'campaign_title': 'FIXTURE — عروض الصيف',
    'campaign_start_date': '2026-12-22 15:43:17',
    'campaign_end_date': '2026-12-24 14:43:17',
    'campaign_budget': 0.05,
    'campaign_daily_budget': 0.05,
    'campaign_bidding': 'click',
    'campaign_objective': 'traffic',
    'ads_type': 'url',
    'ads_url': 'https://mahmoudali.site',
    'ads_placement': 'newsfeed',
    'ads_title': 'FIXTURE — عروض الصيف',
    'ads_description': 'خصم 20% على كل المنتجات',
    'ads_image': 'photos/2026/12/alsrori_b5e6651b2f2a0778de700b6f25ec151b.png',
    'audience_countries': ['62'],
    'audience_gender': 'all',
    'audience_relationship': 'all',
    'audience_age_min': 18,
    'audience_age_max': 45,
    'ads_allow_messages': '1',
    'ads_cta': 'learn',
  };

  AdsDraft draftWith({
    DateTime? start,
    DateTime? end,
    num? budget = 0.05,
    num? dailyBudget = 0.05,
    String relationship = 'all',
  }) =>
      AdsDraft(
        title: 'FIXTURE — عروض الصيف',
        description: 'خصم 20% على كل المنتجات',
        objective: 'traffic',
        bidding: 'click',
        adsType: 'url',
        placement: 'newsfeed',
        url: 'https://mahmoudali.site',
        image: 'photos/2026/12/alsrori_b5e6651b2f2a0778de700b6f25ec151b.png',
        start: start ?? DateTime(2026, 12, 22),
        end: end ?? DateTime(2026, 12, 24),
        budget: budget,
        dailyBudget: dailyBudget,
        countries: const ['62'],
        gender: 'all',
        relationship: relationship,
        ageMin: 18,
        ageMax: 45,
        allowMessages: true,
      );

  test('every key the reference body carries is sent, and nothing else', () {
    final body = draftWith().toJson();
    expect(body.keys.toSet(), reference.keys.toSet(),
        reason: 'an extra key is a field the module has to ignore; a missing one is a lost setting');
  });

  test('the dates go up as plain calendar days, as the contract asks', () {
    final body = draftWith().toJson();
    expect(body['campaign_start_date'], '2026-12-22');
    expect(body['campaign_end_date'], '2026-12-24');
    for (final key in const ['campaign_start_date', 'campaign_end_date']) {
      expect('${body[key]}', matches(RegExp(r'^\d{4}-\d{2}-\d{2}$')),
          reason: '$key must be YYYY-MM-DD: the server sets the clock itself');
      expect('${body[key]}'.contains('T'), isFalse);
      expect('${body[key]}'.contains('Z'), isFalse);
    }
  });

  test('the budgets and the ages are numbers, not the text of a field', () {
    final body = draftWith().toJson();
    expect(body['campaign_budget'], isA<num>());
    expect(body['campaign_daily_budget'], isA<num>());
    expect(body['audience_age_min'], isA<num>());
    expect(body['audience_age_max'], isA<num>());
  });

  test('country ids stay strings and allow_messages stays a "1"/"0" string', () {
    final body = draftWith().toJson();
    expect(body['audience_countries'], isA<List>());
    expect((body['audience_countries'] as List).every((e) => e is String), isTrue);
    expect(body['audience_countries'], ['62']);
    expect(body['ads_allow_messages'], '1');
    expect(AdsDraft(
      title: 'x',
      objective: 'traffic',
      bidding: 'click',
      adsType: 'url',
      placement: 'newsfeed',
      allowMessages: false,
    ).toJson()['ads_allow_messages'], '0');
  });

  test('the media field is the upload path, and an empty one is left out entirely', () {
    final body = draftWith().toJson();
    expect(body['ads_image'], 'photos/2026/12/alsrori_b5e6651b2f2a0778de700b6f25ec151b.png');
    expect('${body['ads_image']}'.startsWith('http'), isFalse);
    final empty = AdsDraft(
      title: 'x',
      objective: 'traffic',
      bidding: 'click',
      adsType: 'url',
      placement: 'newsfeed',
    ).toJson();
    expect(empty.containsKey('ads_image'), isFalse);
    expect(empty.containsKey('ads_video'), isFalse);
  });

  test('the target field follows the ad type, one key at a time', () {
    Map<String, dynamic> forType(String type, {String target = '', String post = ''}) => AdsDraft(
          title: 'x',
          objective: 'traffic',
          bidding: 'click',
          adsType: type,
          placement: 'newsfeed',
          url: 'https://example.com',
          postUrl: post,
          targetId: target,
        ).toJson();

    expect(forType('url')['ads_url'], 'https://example.com');
    expect(forType('post', post: 'https://example.com/p/1')['ads_post_url'], 'https://example.com/p/1');
    expect(forType('page', target: '12')['ads_page'], '12');
    expect(forType('group', target: '13')['ads_group'], '13');
    expect(forType('event', target: '14')['ads_event'], '14');
    expect(forType('page', target: '12').containsKey('ads_url'), isFalse);
  });

  test('the stamp never shifts a day because of the phone timezone', () {
    /* the same calendar day, whatever the phone's zone: the site reads its own clock */
    expect(adsSiteStamp(DateTime(2026, 12, 22)), '2026-12-22');
    expect(adsSiteStamp(DateTime(2026, 12, 22), endOfDay: true), '2026-12-22');
    expect(adsSiteStamp(null), '');
  });

  test('the relationship goes up as the site spells it, and «all» is the default', () {
    expect(draftWith().toJson()['audience_relationship'], 'all');
    for (final v in ['single', 'married', 'divorced', 'widowed']) {
      expect(draftWith(relationship: v).toJson()['audience_relationship'], v);
    }
  });
}
