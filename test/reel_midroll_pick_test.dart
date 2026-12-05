import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/reel_midroll.dart';

Map ad(String id, {String video = 'v.mp4', String image = ''}) => {
      'campaign_id': id,
      'video': video,
      'image': image,
    };

/// The site's once_per_campaign_per_session decides whether a campaign that already played this
/// session may play again. The app used to cap every campaign at one play per session regardless.
void main() {
  test('with once per session on, a campaign that already played is skipped', () {
    final shown = <String>{'a'};
    final picked = pickMidrollAd([ad('a'), ad('b')], oncePerSession: true, shown: shown.contains);
    expect(picked?['campaign_id'], 'b');
  });

  test('with once per session off, a campaign that already played is offered again', () {
    final shown = <String>{'a'};
    final picked = pickMidrollAd([ad('a'), ad('b')], oncePerSession: false, shown: shown.contains);
    expect(picked?['campaign_id'], 'a');
  });

  test('a campaign without an id or without any creative never plays', () {
    expect(pickMidrollAd([ad('', video: 'v.mp4')], oncePerSession: false, shown: (_) => false), isNull);
    expect(pickMidrollAd([{'campaign_id': 'a'}], oncePerSession: false, shown: (_) => false), isNull);
    expect(
        pickMidrollAd([ad('a', video: '', image: 'i.jpg')], oncePerSession: true, shown: (_) => false)?['campaign_id'],
        'a');
  });

  /* campaign 12 was approved for reels but carried no video creative, and the slot used to skip it */
  test('an image-only campaign is eligible for the reel slot', () {
    final picked = pickMidrollAd([
      ad('12', video: '', image: 'https://alsrori.com/files/2026/11/ad.jpg')
    ], oncePerSession: true, shown: (_) => false);
    expect(picked?['campaign_id'], '12');
  });

  test('a post-backed campaign with only text still is eligible', () {
    final picked = pickMidrollAd([
      {'campaign_id': '12', 'video': '', 'image': '', 'title': 'Camp', 'text': 'Body'}
    ], oncePerSession: true, shown: (_) => false);
    expect(picked?['campaign_id'], '12');
    expect(hasAdCreative({'campaign_id': '12', 'title': 'Camp'}), isTrue);
    expect(hasAdCreative({'campaign_id': '12'}), isFalse);
  });

  test('nothing eligible means no ad', () {
    expect(pickMidrollAd([], oncePerSession: true, shown: (_) => false), isNull);
    expect(pickMidrollAd([ad('a')], oncePerSession: true, shown: (_) => true), isNull);
  });
}
