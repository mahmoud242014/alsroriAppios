import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:video_player/video_player.dart';
import 'package:alsrori_app/utilities/ad_billing.dart';
import 'package:alsrori_app/utilities/reel_midroll.dart';
import 'package:alsrori_app/widgets/reel_midroll_ad.dart';

/// M46 mid-reel in-stream ads, driven offline by a fake reel clock
/// (ValueNotifier<VideoPlayerValue>) and fake-time pumps.
class _Cb {
  var pauses = 0, resumes = 0, finished = 0;
}

void main() {
  const cfg = ReelMidrollConfig(
    enabled: true,
    adDuration: 20,
    skipAfterEffective: 5,
    timing: 'random',
    oncePerCampaignPerSession: true,
    adTriggerSeconds: 4,
  );
  final ad = {
    'campaign_id': 11,
    'title': 'Camp',
    'text': 'Body',
    'image': '',
    'video': '',
    'url': 'https://x.test',
  };

  ValueNotifier<VideoPlayerValue> reel(int posSec) => ValueNotifier(
        VideoPlayerValue(duration: const Duration(seconds: 30), position: Duration(seconds: posSec), isPlaying: true),
      );

  final cb = _Cb();

  Future<void> pumpOverlay(
    WidgetTester t,
    ValueNotifier<VideoPlayerValue> r, {
    Map? overrideAd,
    List<Map<String, dynamic>>? impressions,
    List<Map<String, dynamic>>? clicks,
  }) async {
    final oldImp = adImpressionSender, oldClk = adClickSender;
    adImpressionSender = (body) async {
      impressions?.add(body);
      return {'statusCode': 200};
    };
    adClickSender = (body) async {
      clicks?.add(body);
      return {'statusCode': 200};
    };
    addTearDown(() {
      adImpressionSender = oldImp;
      adClickSender = oldClk;
    });
    /* dispose the overlay before the next test swaps the senders: a widget left in its ad phase
       keeps a 1s ticker, and that ticker would bill into the next test's list */
    addTearDown(() => t.pumpWidget(const SizedBox()));
    await t.pumpWidget(MaterialApp(
      home: ReelMidrollAd(
        reel: r,
        config: cfg,
        ad: overrideAd ?? ad,
        placement: 'reels',
        onReelPause: () => cb.pauses++,
        onReelResume: () => cb.resumes++,
        onFinished: () => cb.finished++,
      ),
    ));
    await t.pump();
  }

  testWidgets('countdown pill leads the trigger, then the ad pauses the reel and bills one impression', (t) async {
    final r = reel(0);
    final imps = <Map<String, dynamic>>[];
    await pumpOverlay(t, r, impressions: imps);
    expect(find.byKey(const Key('midroll_countdown')), findsNothing); /* at 0s the pill is still hidden */
    r.value = r.value.copyWith(position: const Duration(seconds: 2));
    await t.pump();
    expect(find.byKey(const Key('midroll_countdown')), findsOneWidget); /* 2s before the 4s trigger */
    r.value = r.value.copyWith(position: const Duration(seconds: 4));
    await t.pump();
    expect(find.byKey(const Key('midroll_countdown')), findsNothing);
    expect(find.byKey(const Key('midroll_skip_countdown')), findsOneWidget); /* ad phase, not yet skippable */
    expect(imps.length, 1);
    expect(imps.single['campaign_id'], '11');
    expect(imps.single['placement'], 'reels');
    expect(cb.pauses, 1); /* the reel paused when the ad started */
    expect(cb.resumes, 0);
  });

  testWidgets('skip unlocks after skipAfterEffective and resumes the reel with a CTA banner', (t) async {
    final r = reel(4);
    await pumpOverlay(t, r);
    await t.pump();
    expect(find.byKey(const Key('midroll_skip')), findsNothing); /* 0 < 5 */
    for (var i = 0; i < 5; i++) {
      await t.pump(const Duration(seconds: 1));
    }
    expect(find.byKey(const Key('midroll_skip')), findsOneWidget); /* 5 >= 5 */
    await t.tap(find.byKey(const Key('midroll_skip')));
    await t.pump();
    expect(find.byKey(const Key('midroll_banner')), findsOneWidget); /* reel resumed, banner stays 5s */
    await t.pump(const Duration(seconds: 5));
    await t.pump();
    expect(find.byKey(const Key('midroll_banner')), findsNothing);
  });

  testWidgets('the ad cuts hard at adDuration even without a skip', (t) async {
    final r = reel(4);
    await pumpOverlay(t, r);
    await t.pump();
    for (var i = 0; i < 19; i++) {
      await t.pump(const Duration(seconds: 1));
    }
    expect(find.byKey(const Key('midroll_banner')), findsNothing); /* 19 < 20 */
    await t.pump(const Duration(seconds: 1));
    expect(find.byKey(const Key('midroll_banner')), findsOneWidget); /* cut at 20 */
  });

  testWidgets('the CTA tap bills exactly one click for the campaign', (t) async {
    final r = reel(4);
    final clks = <Map<String, dynamic>>[];
    await pumpOverlay(t, r, clicks: clks);
    await t.pump();
    await t.tap(find.byKey(const Key('midroll_cta')));
    await t.pump();
    expect(clks.length, 1);
    expect(clks.single['campaign_id'], '11');
    expect((clks.single['event_id'] ?? '').toString().length, 24);
  });

  test('triggerFor: server value wins; fallback math matches the site', () {
    expect(cfg.triggerFor(30), 4); /* precomputed wins */
    const noTrig = ReelMidrollConfig(enabled: true, adDuration: 20, skipAfterEffective: 5, timing: 'random', oncePerCampaignPerSession: true);
    expect(noTrig.triggerFor(10), 4); /* 35% of 10 = 3.5 -> 4, inside 2-5 */
    expect(noTrig.triggerFor(4), 2); /* clamped up to 2 */
    expect(noTrig.triggerFor(60), 5); /* clamped down to 5 */
    const beg = ReelMidrollConfig(enabled: true, adDuration: 20, skipAfterEffective: 5, timing: 'beginning', oncePerCampaignPerSession: true);
    expect(beg.triggerFor(30), 0);
    const mid = ReelMidrollConfig(enabled: true, adDuration: 20, skipAfterEffective: 5, timing: 'midpoint', oncePerCampaignPerSession: true);
    expect(mid.triggerFor(30), 15);
    const end = ReelMidrollConfig(enabled: true, adDuration: 20, skipAfterEffective: 5, timing: 'end', oncePerCampaignPerSession: true);
    expect(end.triggerFor(30), 10);
    expect(end.triggerFor(10), 0); /* never negative */
  });

  test('session marks each campaign once', () {
    final s = ReelMidrollSession();
    expect(s.markShown('11'), isTrue);
    expect(s.markShown('11'), isFalse);
    expect(s.shown('11'), isTrue);
    expect(s.shown('12'), isFalse);
  });

  test('config parse: enabled only on true/1, defaults sane, bad payload null', () {
    expect(ReelMidrollConfig.parse({'data': {'enabled': true, 'ad_duration': 20, 'skip_after_effective': 5, 'timing': 'random', 'ad_trigger_seconds': 7}})!.adTriggerSeconds, 7);
    expect(ReelMidrollConfig.parse({'data': {'enabled': '1'}})!.enabled, isTrue);
    expect(ReelMidrollConfig.parse({'data': {'enabled': false}})!.enabled, isFalse);
    expect(ReelMidrollConfig.parse({'data': {'enabled': true}})!.adDuration, 15);
    expect(ReelMidrollConfig.parse('junk'), isNull);
    expect(ReelMidrollConfig.parse({'data': 'junk'}), isNull);
  });
  testWidgets('an image-only campaign runs as a timed still and bills one impression', (t) async {
    final r = reel(0);
    final imps = <Map<String, dynamic>>[];
    final resumesBefore = cb.resumes; /* cb is shared by the whole file */
    await pumpOverlay(t, r,
        overrideAd: const {
          'campaign_id': 12,
          'title': 'Offer',
          'text': 'Body',
          'image': '',
          'video': '',
          'url': 'https://alsrori.com/x',
        },
        impressions: imps);
    r.value = r.value.copyWith(position: const Duration(seconds: 4));
    await t.pump();
    expect(find.byKey(const Key('midroll_still_text')), findsOneWidget);
    expect(find.byKey(const Key('midroll_skip_countdown')), findsOneWidget);
    /* this file shares the billing seam between tests and an earlier widget can still tick once
       after its test ends, so count only this campaign's bills */
    final mine = imps.where((e) => e['campaign_id'].toString() == '12').toList();
    expect(mine.length, 1);
    expect(mine.single['placement'], 'reels');
    /* let the still play out and the banner expire, so no ticker outlives this test */
    for (var i = 0; i < 20; i++) {
      await t.pump(const Duration(seconds: 1));
    }
    expect(cb.resumes - resumesBefore, 1);
    await t.pump(const Duration(seconds: 5));
    await t.pump();
    expect(find.byKey(const Key('midroll_still_text')), findsNothing);
    expect(imps.where((e) => e['campaign_id'].toString() == '12').length, 1);
  });

}
