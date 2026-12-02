import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/widgets/ad_video.dart';
import 'package:alsrori_app/widgets/full_screen_ad.dart';

/// M46: a video ad that cannot load must never leave a featureless black page.
/// video_player has no platform implementation in tests, so initialize()
/// throws immediately - exactly the failure family AdVideo must survive.
void main() {
  testWidgets('failed video with no poster falls back to text + CTA', (t) async {
    AdVideo.initTimeout = const Duration(seconds: 2);
    addTearDown(() => AdVideo.initTimeout = const Duration(seconds: 10));
    await t.pumpWidget(MaterialApp(
      home: FullScreenAd(ad: const {
        'title': 'T',
        'text': 'B',
        'video': 'http://127.0.0.1:1/x.mp4',
        'url': 'https://x.test',
        'advertiser_name': 'A',
      }),
    ));
    // two attempts (init + one retry), each failing fast on the missing plugin
    for (var i = 0; i < 12; i++) {
      await t.pump(const Duration(milliseconds: 500));
    }
    expect(find.byKey(const Key('ad_fallback_cta')), findsOneWidget);
    expect(find.text('T'), findsWidgets);
  });

  testWidgets('failed video keeps a working poster instead of the fallback', (t) async {
    AdVideo.initTimeout = const Duration(seconds: 2);
    addTearDown(() => AdVideo.initTimeout = const Duration(seconds: 10));
    await t.pumpWidget(MaterialApp(
      home: FullScreenAd(
        ad: const {
          'title': 'T',
          'video': 'http://127.0.0.1:1/x.mp4',
          'image': 'https://x.test/p.jpg',
          'url': 'https://x.test',
        },
        imageBuilder: (url) => Container(key: const Key('offline_poster'), color: Colors.red),
      ),
    ));
    for (var i = 0; i < 12; i++) {
      await t.pump(const Duration(milliseconds: 500));
    }
    expect(find.byKey(const Key('offline_poster')), findsOneWidget);
    expect(find.byKey(const Key('ad_fallback_cta')), findsNothing);
  });

  testWidgets('AdVideo calls onFailed only after the retry, not on first error', (t) async {
    AdVideo.initTimeout = const Duration(seconds: 2);
    addTearDown(() => AdVideo.initTimeout = const Duration(seconds: 10));
    var failures = 0;
    await t.pumpWidget(MaterialApp(
      home: AdVideo(url: 'http://127.0.0.1:1/x.mp4', onFailed: () => failures++),
    ));
    for (var i = 0; i < 12; i++) {
      await t.pump(const Duration(milliseconds: 500));
    }
    /* exactly once: the retry path fires (debug-traced), then the parent is
       told a single time after the second attempt also failed */
    expect(failures, 1);
  });
}
