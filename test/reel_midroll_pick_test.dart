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

  test('a campaign without media or without an id never plays', () {
    expect(pickMidrollAd([ad('', video: 'v.mp4')], oncePerSession: false, shown: (_) => false), isNull);
    expect(pickMidrollAd([ad('a', video: '', image: '')], oncePerSession: false, shown: (_) => false), isNull);
    expect(
        pickMidrollAd([ad('a', video: '', image: 'i.jpg')], oncePerSession: true, shown: (_) => false)?['campaign_id'],
        'a');
  });

  test('nothing eligible means no ad', () {
    expect(pickMidrollAd([], oncePerSession: true, shown: (_) => false), isNull);
    expect(pickMidrollAd([ad('a')], oncePerSession: true, shown: (_) => true), isNull);
  });
}
