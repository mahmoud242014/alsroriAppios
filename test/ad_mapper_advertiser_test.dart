import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/ad_mapper.dart';

/// The advertiser block of a placement entry: who owns the ad, their picture and badge, and whether
/// the ad carries a real post or only a target.
void main() {
  Map<String, dynamic> base() => {
        'campaign_id': 12,
        'title': 'Sale',
        'description': 'Half price',
        'image': 'https://alsrori.com/files/2026/11/ad.jpg',
        'url': 'https://alsrori.com/page',
      };

  test('a user advertiser carries the picture and badge', () {
    final raw = base()
      ..['advertiser'] = {
        'type': 'user',
        'user_id': 7,
        'name': 'Mahmoud',
        'picture': 'https://alsrori.com/files/2026/11/a.jpg',
        'verified': 1,
      };
    final ad = mapPlacementAd(raw)!;
    expect(ad['advertiser_name'], 'Mahmoud');
    expect(ad['advertiser_picture'], 'https://alsrori.com/files/2026/11/a.jpg');
    expect(ad['advertiser_verified'], true);
    expect(ad['advertiser_type'], 'user');
    expect(ad['advertiser_user_id'], 7);
    expect(ad['post_id'], 0);
  });

  test('a page ad uses the page picture, name and badge', () {
    final raw = base()
      ..['advertiser'] = {'type': 'page', 'user_id': 3, 'name': 'Owner', 'verified': 0}
      ..['page'] = {
        'page_id': 44,
        'page_name': 'Alsrori Shop',
        'page_picture': 'https://alsrori.com/files/2026/11/p.jpg',
        'verified': true,
      };
    final ad = mapPlacementAd(raw)!;
    expect(ad['advertiser_name'], 'Alsrori Shop');
    expect(ad['advertiser_picture'], 'https://alsrori.com/files/2026/11/p.jpg');
    expect(ad['advertiser_verified'], true, reason: 'the page is verified');
    expect(ad['page_id'], 44);
    expect(ad['advertiser_user_id'], 3);
  });

  test('a post ad carries its post id so the card can render the real post', () {
    final raw = base()
      ..['post_id'] = 9001
      ..['allow_messages'] = true
      ..['advertiser'] = {'type': 'user', 'user_id': 7, 'name': 'Mahmoud', 'picture': 'javascript:alert(1)'};
    final ad = mapPlacementAd(raw)!;
    expect(ad['post_id'], 9001);
    expect(ad['allow_messages'], true);
    expect(ad['advertiser_picture'], '', reason: 'only http(s) pictures are kept');
  });

  test('a missing advertiser block leaves the fields empty, not broken', () {
    final ad = mapPlacementAd(base())!;
    expect(ad['advertiser_name'], '');
    expect(ad['advertiser_picture'], '');
    expect(ad['advertiser_verified'], false);
    expect(ad['advertiser_type'], 'user');
    expect(ad['page_id'], 0);
  });
}
