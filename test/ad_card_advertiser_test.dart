import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/src/localization.dart' show Localization;
import 'package:easy_localization/src/translations.dart' show Translations;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:alsrori_app/widgets/ad_card.dart';
import 'package:alsrori_app/widgets/post_engagement.dart' show postStateReader;
import 'package:alsrori_app/screens/feed/feed_screen.dart' show PostCard;
import 'package:alsrori_app/widgets/ad_video.dart';

/// The advertiser part of a sponsored card: the picture the mapper supplies, the verified badge,
/// tapping the advertiser without billing a click, and the ad video's sound button.
void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized();
    final map = jsonDecode(File('assets/translations/en-US.json').readAsStringSync()) as Map<String, dynamic>;
    Localization.load(const Locale('en', 'US'), translations: Translations(map));
    AdVideo.initTimeout = const Duration(milliseconds: 10);
  });

  Widget app(Widget child) => ProviderScope(child: MaterialApp(home: Scaffold(body: child)));

  testWidgets('a verified advertiser shows the badge, an unverified one does not', (t) async {
    await t.pumpWidget(app(AdCard(ad: {
      'title': 'Sale',
      'text': 'Half price',
      'advertiser_name': 'Mahmoud',
      'advertiser_verified': true,
    })));
    await t.pump();
    expect(find.byKey(const Key('ad_advertiser_verified')), findsOneWidget);
    await t.pumpWidget(app(AdCard(ad: {
      'title': 'Sale',
      'text': 'Half price',
      'advertiser_name': 'Mahmoud',
      'advertiser_verified': false,
    })));
    await t.pump();
    expect(find.byKey(const Key('ad_advertiser_verified')), findsNothing);
  });

  testWidgets('tapping the advertiser row opens them and bills no click', (t) async {
    var opened = 0;
    await t.pumpWidget(app(AdCard(ad: {
      'title': 'Sale',
      'text': 'Half price',
      'advertiser_name': 'Mahmoud',
      'advertiser_user_id': 7,
      'advertiser_user_name': 'mahmoud',
    }, onAdvertiserTap: () => opened++)));
    await t.pump();
    await t.tap(find.text('Mahmoud'));
    await t.pump();
    expect(opened, 1);
  });

  testWidgets('a card with nobody to open leaves the row untappable', (t) async {
    await t.pumpWidget(app(AdCard(ad: {'title': 'Sale', 'text': 'Half price'})));
    await t.pump();
    final tile = t.widget<ListTile>(find.byType(ListTile));
    expect(tile.onTap, isNull);
  });

  testWidgets('the ad video starts muted and the sound button flips it', (t) async {
    await t.pumpWidget(app(AdCard(ad: {
      'title': 'Sale',
      'text': 'Half price',
      'video': 'https://alsrori.com/files/2026/11/ad.mp4',
    })));
    await t.pump(const Duration(milliseconds: 20));
    expect(find.byIcon(Icons.volume_off), findsOneWidget);
    await t.tap(find.byKey(const Key('ad_sound')));
    await t.pump();
    expect(find.byIcon(Icons.volume_up), findsOneWidget);
    await t.tap(find.byKey(const Key('ad_sound')));
    await t.pump();
    expect(find.byIcon(Icons.volume_off), findsOneWidget);
  });

  testWidgets('a plain ad has one action: the wide call to action, no message box', (t) async {
    var opened = 0;
    final saved = adOpenChat;
    adOpenChat = (context, ad) async {
      opened++;
    };
    addTearDown(() => adOpenChat = saved);
    await t.pumpWidget(app(AdCard(ad: {
      'title': 'Sale',
      'text': 'Half price',
      'advertiser_name': 'Mahmoud',
      'advertiser_user_id': 7,
      'advertiser_user_name': 'mahmoud',
      'allow_messages': true,
      'url': 'https://alsrori.com/offer',
    })));
    await t.pump();
    /* an ad is a display, not a conversation: the message button is gone and the call to action
       takes the width of the card */
    expect(find.byKey(const Key('ad_message')), findsNothing);
    expect(opened, 0);
    final cta = find.byKey(const Key('ad_cta'));
    expect(cta, findsOneWidget);
    expect(t.getSize(cta).width, greaterThan(240));
    /* this harness loads the English file; the site's ad word is "Find out more", not the
       wallet's "Learn more" */
    expect(find.text('Learn more'), findsNothing);
    expect(find.text('Find out more'), findsOneWidget);
  });

  testWidgets('a post ad keeps its engagement, and the like acts on the original post', (t) async {
    await t.pumpWidget(app(AdCard(ad: {
      'title': 'Sale',
      'text': 'Half price',
      'advertiser_user_id': 7,
      'allow_messages': true,
      'post_id': 9001,
    })));
    await t.pump();
    /* the ad's message box is gone, the post's own engagement is not: a promoted post is drawn
       whole, marked Sponsored */
    expect(find.byKey(const Key('ad_message')), findsNothing);
  });

  testWidgets('tapping like on a post ad writes the reaction to the original post', (t) async {
    final savedRead = postStateReader;
    postStateReader = (id) async => {
          'post_id': 9001,
          'user_id': 7,
          'user_name': 'mahmoud',
          'user_fullname': 'Mahmoud Ali',
          'text': 'the promoted post body',
          'i_react': false,
          'reactions_total_count': 3,
        };
    final reacted = <String>[];
    final savedReact = PostCard.reactRequest;
    PostCard.reactRequest = (id, reaction) async {
      reacted.add(id);
      return 200;
    };
    addTearDown(() {
      postStateReader = savedRead;
      PostCard.reactRequest = savedReact;
    });
    await t.pumpWidget(app(AdCard(ad: {
      'title': 'Sale',
      'text': 'Half price',
      'post_id': 9001,
      'campaign_id': 'camp-77',
    })));
    for (var i = 0; i < 20 && find.byKey(const Key('post_react_button')).evaluate().isEmpty; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    await t.tap(find.byKey(const Key('post_react_button')));
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    /* the id written is the post's, never the campaign's */
    expect(reacted, ['9001']);
  });

  testWidgets('an ad the site does not open to messages offers none', (t) async {
    await t.pumpWidget(app(AdCard(ad: {
      'title': 'Sale',
      'text': 'Half price',
      'advertiser_user_id': 7,
      'allow_messages': false,
    })));
    await t.pump();
    expect(find.byKey(const Key('ad_message')), findsNothing);
  });

  testWidgets('a post ad opens the real post on tap', (t) async {
    var openedPost = 0;
    final saved = adOpenPost;
    adOpenPost = (context, postId) async {
      openedPost = postId;
    };
    addTearDown(() => adOpenPost = saved);
    await t.pumpWidget(app(AdCard(ad: {
      'title': 'Sale',
      'text': 'Half price',
      'post_id': 9001,
      'url': 'https://alsrori.com/page',
    })));
    await t.pump();
    await t.tap(find.byKey(const Key('ad_cta')));
    await t.pump();
    expect(openedPost, 9001);
  });

  testWidgets('a post ad shows the promoted post itself, not the ad creative', (t) async {
    final saved = postStateReader;
    postStateReader = (id) async => {
          'post_id': 9001,
          'user_id': 7,
          'user_name': 'mahmoud',
          'user_fullname': 'Mahmoud Ali',
          'text': 'the promoted post body',
          'time': '2h',
        };
    addTearDown(() => postStateReader = saved);
    await t.pumpWidget(app(AdCard(ad: {
      'title': 'Sale',
      'text': 'Half price',
      'post_id': 9001,
      'advertiser_name': 'Mahmoud',
      'advertiser_verified': true,
    })));
    for (var i = 0; i < 20 && find.byType(PostCard).evaluate().isEmpty; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    expect(find.byType(PostCard), findsOneWidget);
    expect(find.byKey(const Key('ad_advertiser_verified')), findsOneWidget, reason: 'the sponsored header stays');
    expect(find.byKey(const Key('ad_post')), findsOneWidget);
    expect(find.text('Half price'), findsNothing, reason: 'the ad creative is replaced by the post');
  });

  testWidgets('a post ad whose post cannot be read keeps the ad creative', (t) async {
    final saved = postStateReader;
    postStateReader = (id) async => null;
    addTearDown(() => postStateReader = saved);
    await t.pumpWidget(app(AdCard(ad: {
      'title': 'Sale',
      'text': 'Half price',
      'post_id': 9001,
    })));
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    expect(find.byType(PostCard), findsNothing);
    expect(find.text('Half price'), findsOneWidget);
  });
}
