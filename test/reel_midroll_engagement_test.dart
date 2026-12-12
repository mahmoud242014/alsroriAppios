import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:video_player/video_player.dart';
import 'package:alsrori_app/utilities/ad_billing.dart';
import 'package:alsrori_app/utilities/reel_midroll.dart';
import 'package:alsrori_app/widgets/post_engagement.dart';
import 'package:alsrori_app/widgets/reel_midroll_ad.dart';

/// A reel ad that is a promoted post carries that post's own likes, comments and share.
/// A plain campaign creative carries none, and must draw no rail rather than zeros.
void main() {
  const cfg = ReelMidrollConfig(
    enabled: true,
    adDuration: 20,
    skipAfterEffective: 5,
    timing: 'random',
    oncePerCampaignPerSession: true,
    adTriggerSeconds: 4,
  );

  Map ad({int? postId}) => {
        'campaign_id': 11,
        'title': 'Camp',
        'text': 'Body',
        'image': '',
        'video': '',
        'url': 'https://x.test',
        if (postId != null) 'post_id': postId,
      };

  ValueNotifier<VideoPlayerValue> reel(int posSec) => ValueNotifier(
        VideoPlayerValue(
            duration: const Duration(seconds: 30),
            position: Duration(seconds: posSec),
            isPlaying: true),
      );

  late Map<String, dynamic>? post;
  late List<Map<String, dynamic>> reacts;

  setUp(() {
    post = {
      'post_id': '77',
      'reactions_total_count': '12',
      'comments': '3',
      'i_react': false,
    };
    reacts = [];
    postStateReader = (id) async => id == '77' ? post : null;
    reactSender = (path, body) async {
      reacts.add({'path': path, ...body});
      return {'statusCode': 200, 'body': {'status': 'success'}};
    };
  });

  Future<void> pumpToAd(WidgetTester t, Map theAd) async {
    final oldImp = adImpressionSender;
    adImpressionSender = (body) async => {'statusCode': 200};
    addTearDown(() {
      adImpressionSender = oldImp;
      postStateReader = (id) async => null;
      reactSender = (path, body) async => {'statusCode': 200};
    });
    addTearDown(() => t.pumpWidget(const SizedBox()));
    final r = reel(0);
    await t.pumpWidget(MaterialApp(
      home: ReelMidrollAd(
        reel: r,
        config: cfg,
        ad: theAd,
        placement: 'reels',
        onReelPause: () {},
        onReelResume: () {},
        onFinished: () {},
      ),
    ));
    await t.pump();
    /* past the trigger, so the ad phase starts */
    r.value = r.value.copyWith(position: const Duration(seconds: 6));
    await t.pump();
    await t.pump();
  }

  testWidgets('a campaign with no promoted post draws no engagement rail', (t) async {
    await pumpToAd(t, ad());
    expect(find.byKey(const Key('midroll_like')), findsNothing);
    expect(find.byKey(const Key('midroll_comment')), findsNothing);
    expect(find.byKey(const Key('midroll_share')), findsNothing);
  });

  testWidgets('a promoted post ad shows the post\'s real likes and comments', (t) async {
    await pumpToAd(t, ad(postId: 77));
    expect(find.byKey(const Key('midroll_like')), findsOneWidget);
    expect(find.text('12'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(find.byIcon(Icons.favorite_border), findsOneWidget);
  });

  testWidgets('tapping like writes the reaction and flips the heart', (t) async {
    await pumpToAd(t, ad(postId: 77));
    await t.tap(find.byKey(const Key('midroll_like')));
    await t.pump();
    expect(reacts.single['path'], 'feed/post/react');
    expect(reacts.single['id'], '77');
    expect(find.text('13'), findsOneWidget);
    expect(find.byIcon(Icons.favorite), findsOneWidget);
  });

  testWidgets('an unknown outcome re-reads the truth instead of keeping a guess', (t) async {
    await pumpToAd(t, ad(postId: 77));
    reactSender = (path, body) async => {'statusCode': 500};
    post = {
      'post_id': '77',
      'reactions_total_count': '40',
      'comments': '3',
      'i_react': false,
    };
    await t.tap(find.byKey(const Key('midroll_like')));
    await t.pump();
    await t.pump();
    expect(find.text('40'), findsOneWidget);
    expect(find.byIcon(Icons.favorite_border), findsOneWidget);
  });
}
