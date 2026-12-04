import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/screens/feed/money_gifts.dart' show moneyStatusFetcher;
import 'package:alsrori_app/screens/feed/ad_campaign_screens.dart';
import 'package:alsrori_app/screens/feed/ad_preview.dart' show adPostThumb;

const info = {
  'wallet_balance_formatted': 'E933.50',
  'cost_per_click_formatted': 'E0.05',
  'cost_per_view_formatted': 'E0.01'
};

Map<String, dynamic> myPosts(List posts) => {
      'statusCode': 200,
      'body': {'data': posts, 'has_more': false}
    };

void main() {
  setUp(() {
    setWalletCaps({'ads_write': true});
    moneyStatusFetcher = (path) async => {'statusCode': 200, 'body': {'data': {'ads_app_enabled': 1, 'transfers_app_enabled': 1}}};
  });
  late List<List<dynamic>> calls;
  setUp(() {
    calls = [];
    adVideoPicker = (c, b) async => 'videos/2026/11/a.mp4';
  });

  Future<Map<String, dynamic>> fake(String p, Map<String, dynamic> b) async {
    calls.add([p, b]);
    return {'statusCode': 200, 'body': {'data': {'reach': 1}}};
  }

  Future<void> pump(WidgetTester t) async {
    t.view.physicalSize = const Size(800, 3000);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(home: CampaignFormScreen(info: info, post: fake)));
    await t.pumpAndSettle();
  }

  Future<void> chooseType(WidgetTester t, String label) async {
    await t.tap(find.byKey(const ValueKey('ad-type')));
    await t.pumpAndSettle();
    await t.tap(find.text(label).last);
    await t.pumpAndSettle();
  }

  testWidgets('post type loads my posts and picking one fills the link that is sent',
      (t) async {
    final asked = <String>[];
    adsMyPostsFetcher = (p, q) async {
      asked.add('$p ${q['offset']}');
      return myPosts([
        {'post_id': 11, 'url': 'https://alsrori.com/posts/11', 'text': 'بيع سيارة', 'has_photo': true, 'has_video': false},
        {'post_id': 12, 'url': 'https://alsrori.com/posts/12', 'text': '', 'has_photo': false, 'has_video': true},
      ]);
    };
    await pump(t);
    await chooseType(t, 'One of my posts');
    expect(asked, ['feed/ads/my_posts 0']);
    expect(find.byKey(const ValueKey('ad-myposts')), findsOneWidget);
    expect(find.byKey(const ValueKey('ad-url')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('ad-myposts')));
    await t.pumpAndSettle();
    await t.tap(find.text('بيع سيارة').last);
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('ad-title')), 'Sale');
    await t.enterText(find.byKey(const ValueKey('ad-budget')), '100');
    for (final k in ['ad-start', 'ad-end']) {
      await t.tap(find.byKey(ValueKey(k)));
      await t.pumpAndSettle();
      await t.tap(find.text('OK'));
      await t.pumpAndSettle();
    }
    await t.tap(find.byKey(const ValueKey('ad-submit')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('ad-confirm-yes')));
    await t.pumpAndSettle();
    expect(calls.length, 1);
    final b = calls[0][1] as Map;
    expect(b['ads_type'], 'post');
    expect(b['ads_post_url'], 'https://alsrori.com/posts/11');
    expect(b['ads_url'], '');
  });

  testWidgets('a text-less post is labelled by its media, empty list and failure have their states',
      (t) async {
    var n = 0;
    adsMyPostsFetcher = (p, q) async => ++n == 1
        ? {'statusCode': 500, 'body': <String, dynamic>{}}
        : myPosts([
            {'post_id': 12, 'url': 'https://alsrori.com/posts/12', 'text': '', 'has_photo': false, 'has_video': true},
          ]);
    await pump(t);
    await chooseType(t, 'One of my posts');
    expect(find.byKey(const ValueKey('ad-myposts-error')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('ad-myposts-retry')));
    await t.pumpAndSettle();
    expect(n, 2);
    await t.tap(find.byKey(const ValueKey('ad-myposts')));
    await t.pumpAndSettle();
    expect(find.text('Video post'), findsWidgets);
    await t.tapAt(const Offset(5, 5));
    await t.pumpAndSettle();
  });

  testWidgets('submitting a post ad without a link or a pick is refused locally',
      (t) async {
    adsMyPostsFetcher = (p, q) async => myPosts(const []);
    await pump(t);
    await chooseType(t, 'One of my posts');
    expect(find.byKey(const ValueKey('ad-myposts-empty')), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('ad-title')), 'Sale');
    await t.enterText(find.byKey(const ValueKey('ad-budget')), '100');
    await t.tap(find.byKey(const ValueKey('ad-submit')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('ad-error')), findsOneWidget);
    expect(calls, isEmpty);
  });

  testWidgets('picker rows are post cards with author and media; preview shows the chosen post before create',
      (t) async {
    adsMyPostsFetcher = (p, q) async => myPosts([
          {'post_id': 21, 'url': 'https://alsrori.com/posts/21', 'text': 'Red car', 'has_photo': true, 'user_fullname': 'Mahmoud Ali', 'photo': 'https://alsrori.com/files/a_thumb.jpg', 'time': '2h'},
          {'post_id': 22, 'url': 'https://alsrori.com/posts/22', 'text': '', 'has_video': true, 'user_fullname': 'Mahmoud Ali', 'thumbnail': 'https://alsrori.com/files/v_thumb.jpg'},
        ]);
    await pump(t);
    await chooseType(t, 'One of my posts');
    expect(find.byKey(const ValueKey('ad-mypost-21')), findsOneWidget);
    expect(find.byKey(const ValueKey('ad-mypost-22')), findsOneWidget);
    expect(find.text('Mahmoud Ali'), findsNWidgets(2)); // author on each card
    expect(find.text('Red car'), findsOneWidget);
    expect(find.text('Video post'), findsOneWidget); // text-less post is named by its media
    expect(find.byIcon(Icons.play_arrow), findsOneWidget); // the video card carries the play badge
    expect(find.byType(Image), findsNWidgets(2)); // both cards ask for their thumbnail
    expect(adPostThumb({'photo': 'files/2026/11/x.jpg'}), endsWith('/content/uploads/files/2026/11/x.jpg'));
    await t.tap(find.byKey(const ValueKey('ad-mypost-21')));
    await t.pumpAndSettle();
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('ad-title')), 'Sale');
    await t.enterText(find.byKey(const ValueKey('ad-budget')), '100');
    for (final k in ['ad-start', 'ad-end']) {
      await t.tap(find.byKey(ValueKey(k)));
      await t.pumpAndSettle();
      await t.tap(find.text('OK'));
      await t.pumpAndSettle();
    }
    await t.scrollUntilVisible(find.byKey(const ValueKey('ad-submit')), 300, scrollable: find.byType(Scrollable).first);
    await t.tap(find.byKey(const ValueKey('ad-submit')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('ad-preview-post')), findsOneWidget);
    expect(find.text('Red car'), findsOneWidget);
    expect(find.text('https://alsrori.com/posts/21'), findsNothing); // preview shows the card, target row shows the link label
    expect(calls, isEmpty); // nothing is created while previewing
    await t.tap(find.byKey(const ValueKey('ad-confirm-no')));
    await t.pumpAndSettle();
    expect(calls, isEmpty);
    expect(find.byKey(const ValueKey('ad-myposts')), findsOneWidget);
    await t.scrollUntilVisible(find.byKey(const ValueKey('ad-submit')), 300, scrollable: find.byType(Scrollable).first);
    await t.tap(find.byKey(const ValueKey('ad-submit')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('ad-confirm-yes')));
    await t.pumpAndSettle();
    expect(calls.length, 1);
    expect((calls[0][1] as Map)['ads_post_url'], 'https://alsrori.com/posts/21');
  });
}
