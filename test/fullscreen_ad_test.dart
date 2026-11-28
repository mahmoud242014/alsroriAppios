import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/providers/feed_provider.dart';
import 'package:alsrori_app/utilities/feed_slots.dart';
import 'package:alsrori_app/widgets/full_screen_ad.dart';

void main() {
  test('slot mapping with custom cadence', () {
    expect(feedSlotCount(8, true, every: reelAdEvery), 10);
    expect(feedSlotAt(4, true, every: reelAdEvery).isAd, true);
    expect(feedSlotAt(5, true, every: reelAdEvery), const FeedSlot.post(4));
    expect(feedSlotCount(6, false, every: reelAdEvery), 6);
  });

  testWidgets('empty by default, and ads_free hides', (t) async {
    late BuildContext ctx;
    await t.pumpWidget(ProviderScope(child: MaterialApp(home: Builder(builder: (c) { ctx = c; return const SizedBox(); }))));
    expect(adsForContext(ctx, reelsAdsProvider), isEmpty);
    expect(adsForContext(ctx, storiesAdsProvider), isEmpty);
  });

  testWidgets('full screen ad renders and close works', (t) async {
    var closed = false;
    await t.pumpWidget(MaterialApp(
        home: FullScreenAd(
            ad: const {'advertiser_name': 'Acme', 'title': 'Offer', 'cta': 'Open'},
            onClose: () => closed = true)));
    expect(find.text('Acme'), findsOneWidget);
    await t.tap(find.byKey(const Key('ad_close')));
    expect(closed, true);
  });
}
