import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/feed/feed_screen.dart' show storyTrayEntries;
import 'package:alsrori_app/utilities/ad_mapper.dart';

/// The placement answer has come as a bare list and can come as an object holding the list. Either
/// way the placement must still produce its cards: a shape change on the site used to turn every
/// placement into no ads without a word.
Map<String, dynamic> _ad(int id) => {
      'campaign_id': id,
      'title': 'عرض $id',
      'description': 'نص الإعلان',
      'image': 'https://alsrori.com/uploads/ads/$id.jpg',
      'url': 'https://alsrori.com/page',
      'advertiser': {'type': 'user', 'user_id': 7, 'name': 'محمود', 'verified': 1},
      'post_id': 300 + id,
      'allow_messages': true,
    };

void main() {
  test('a bare list is read as before', () {
    final ads = mapPlacementAds([_ad(11), _ad(12)]);
    expect(ads.map((a) => a['campaign_id']), [11, 12]);
    expect(ads.first['advertiser_name'], 'محمود');
  });

  test('an object holding the list under any of its names is read too', () {
    for (final key in ['ads', 'campaigns', 'items', 'results', 'data', 'rows']) {
      final ads = mapPlacementAds({key: [_ad(16)]});
      expect(ads.length, 1, reason: 'the list under "$key" was ignored');
      expect(ads.single['campaign_id'], 16);
    }
  });

  test('one level deeper is read too', () {
    final ads = mapPlacementAds({
      'data': {'ads': [_ad(13)]}
    });
    expect(ads.single['campaign_id'], 13);
  });

  test('an object with no list is no ads, not a crash', () {
    expect(mapPlacementAds({'per_click': 1, 'wallet_balance': 0}), isEmpty);
    expect(mapPlacementAds(null), isEmpty);
    expect(mapPlacementAds('nope'), isEmpty);
  });

  test('an entry with no campaign id is dropped, and the rest survive', () {
    final ads = mapPlacementAds([
      {'title': 'بلا رقم'},
      _ad(11),
    ]);
    expect(ads.length, 1);
    expect(ads.single['campaign_id'], 11);
  });

  test('a relative image is dropped as a creative, the ad still shows its text', () {
    final ads = mapPlacementAds({
      'ads': [
        {'campaign_id': 20, 'title': 'عنوان', 'image': 'uploads/ads/x.jpg'}
      ]
    });
    expect(ads.single['image'], '');
    expect(ads.single['title'], 'عنوان');
  });

  test('a video creative makes a tile that carries the video, not an empty one', () {
    final ads = mapPlacementAds({
      'data': [
        {
          'campaign_id': 16,
          'ads_type': 'post',
          'placement': 'stories',
          'advertiser_name': 'Mahmoud Ali',
          'advertiser': {'type': 'user', 'name': 'Mahmoud Ali', 'picture': 'https://alsrori.com/p.jpg', 'verified': true},
          'title': 'عرض فيديو',
          'description': 'نص',
          'image': '',
          'video': 'https://pub-abc.r2.dev/uploads/videos/2026/12/x.mp4',
          'url': 'https://alsrori.com/posts/548',
        }
      ]
    });
    final entries = storyTrayEntries(const [], ads);
    expect(entries.length, 1);
    final tile = entries.single;
    expect(tile['is_ad'], isTrue);
    final items = (tile['items'] as List).cast<Map>();
    expect(items.single['type'], 'video');
    expect(items.single['src'], contains('.mp4'));
    expect(tile['photo'], 'https://alsrori.com/p.jpg', reason: 'the advertiser picture stands in for a missing still');
  });

  test('a picture creative still makes a photo tile', () {
    final ads = mapPlacementAds([_ad(11)]);
    final tile = storyTrayEntries(const [], ads).single;
    expect((tile['items'] as List).single['type'], 'photo');
    expect(tile['photo'], contains('.jpg'));
  });
}
