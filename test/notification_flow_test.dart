import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_image_mock/network_image_mock.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:alsrori_app/providers/feed_provider.dart';
import 'package:alsrori_app/screens/feed/account_overview_screens.dart';
import 'package:alsrori_app/screens/feed/affiliates_screen.dart';
import 'package:alsrori_app/utilities/ads_api.dart';
import 'package:alsrori_app/screens/ads/ads_campaigns_screen.dart';
import 'package:alsrori_app/screens/feed/explore_screen.dart';
import 'package:alsrori_app/screens/feed/wallet_summary_screen.dart';
import 'package:alsrori_app/screens/feed/feed_screen.dart' show PostCard;
import 'package:alsrori_app/screens/feed/forums_screen.dart';
import 'package:alsrori_app/screens/feed/merits_screen.dart';
import 'package:alsrori_app/screens/feed/points_screen.dart';
import 'package:alsrori_app/screens/feed/post_detail_screen.dart';
import 'package:alsrori_app/screens/feed/reels_screen.dart';
import 'package:alsrori_app/screens/feed/space_screen.dart';
import 'package:alsrori_app/screens/notifications/notifications_screen.dart';
import 'package:alsrori_app/widgets/photo_gallery.dart';

Map<String, dynamic> n(String action, String name, String url,
        {String nodeType = 'post'}) =>
    {
      'action': action,
      'name': name,
      'message': 'x',
      'url': url,
      'seen': '0',
      'node_type': nodeType,
      'time': '2026-11-28 17:31:27',
      'user_picture': ''
    };

class _P extends RouteInformationParser<int> {
  @override
  Future<int> parseRouteInformation(RouteInformation r) async => 0;
}

class _D extends RouterDelegate<int>
    with ChangeNotifier, PopNavigatorRouterDelegateMixin<int> {
  @override
  final navigatorKey = GlobalKey<NavigatorState>();
  @override
  Widget build(BuildContext context) => Navigator(
        key: navigatorKey,
        pages: const [MaterialPage(child: NotificationsScreen())],
        onDidRemovePage: (_) {},
      );
  @override
  Future<void> setNewRoutePath(int c) async {}
}

void main() {
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets(
      'real Notifications screen: tap opens real PostDetail/PostCard, back returns to list; comment and reel targets; unavailable states',
      (t) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync().path,
    );
    final loaded = <String>[];
    debugPostLoader = (id) async {
      loaded.add(id);
      if (id == '404') throw 'gone';
      if (id == '77')
        return {
          'post_id': '77',
          'post_type': 'reel',
          'reel': {'source': 'x'}
        };
      return {
        'post_id': id,
        'post_type': 'text',
        'privacy': 'public',
        'time': '2026-11-28 17:31:27',
        'text_plain': 'post body $id',
        'post_author_name': 'Author $id',
        'post_author_picture': 'https://example.com/a.jpg',
        'reactions_total_count': 2,
        'comments': '1',
        'shares': '0',
        'photos': [],
      };
    };
    final spaceCalls = <String>[];
    debugNotificationsApi = (endpoint, q) async {
      spaceCalls.add('$endpoint ${q ?? {}}');
      if (endpoint == 'feed/photo/resolve') {
        final id = q?['id'];
        if (id == '3')
          return {
            'statusCode': 200,
            'body': {
              'data': {
                'photo_id': '3',
                'image': 'https://example.com/p3.jpg',
                'post_id': '51',
                'comment_id': null
              }
            }
          };
        if (id == '6')
          return {
            'statusCode': 200,
            'body': {
              'data': {
                'photo_id': '6',
                'image': 'https://example.com/p6.jpg',
                'post_id': '52',
                'comment_id': null,
                'index': 1,
                'is_single': false,
                'photos': [
                  {'photo_id': '6', 'source': 'https://example.com/a.jpg'},
                  {'photo_id': '7', 'source': 'https://example.com/b.jpg'},
                  {'photo_id': '8', 'source': 'https://example.com/c.jpg'}
                ]
              }
            }
          };
        if (id == '5')
          return {
            'statusCode': 200,
            'body': {
              'data': {
                'photo_id': '5',
                'image': 'https://example.com/p5.jpg',
                'post_id': '24',
                'comment_id': q?['comment_id'] == '9' ? '9' : null
              }
            }
          };
        return {'statusCode': 404, 'body': {}};
      }
      final name = q?['name'];
      if (name == 'my-group')
        return {
          'statusCode': 200,
          'body': {
            'data': {'type': 'group', 'id': '9'}
          }
        };
      if (name == 'gone-page') return {'statusCode': 404, 'body': {}};
      return {'statusCode': 500, 'body': {}};
    };
    final reelCalls = <String>[];
    Map<String, dynamic> reel(String id) => {
          'post_id': id,
          'post_type': 'reel',
          'reel': {'source': 'https://example.com/$id.mp4'},
          'time': '2026-11-28 17:31:27',
          'post_author_name': 'R$id',
          'reactions_total_count': 0,
          'comments': '1',
          'shares': '0'
        };
    debugReelsApi = (endpoint, q) async {
      reelCalls.add('$endpoint ${q ?? {}}');
      if (endpoint == 'feed/posts')
        return {
          'statusCode': 200,
          'body': {
            'data': [reel('5'), reel('6')],
            'has_more': false
          }
        };
      if (q?['id'] == '77')
        return {
          'statusCode': 200,
          'body': {'data': reel('77')}
        };
      return {'statusCode': 404, 'body': {}};
    };
    final origMerits = meritsFetcher;
    final origAffiliates = affiliatesFetcher;
    debugForumsApi = (endpoint, q) async => {
          'statusCode': 200,
          'body': {
            'data': {
              'thread': {
                'title': 'موضوع ترحيب',
                'author_name': 'الإدارة',
                'text_plain': 'أول موضوع'
              },
              'replies': [
                {'author_name': 'U1', 'text_plain': 'أول رد'}
              ],
              'has_more': false
            }
          }
        };
    meritsFetcher = (q) async => {
          'statusCode': 200,
          'body': {
            'data': {
              'balance': {'max': 10, 'sent': 3, 'remaining': 7, 'received': 2},
              'cycle': {'start_date': '2026-11-01', 'end_date': '2026-11-30'},
              'categories': [],
              'top_users': [],
              'ranking': []
            }
          }
        };
    affiliatesFetcher = (o) async => {
          'statusCode': 200,
          'body': {
            'data': {
              'link': 'https://x.test/?ref=a',
              'balance': 12.5,
              'balance_formatted': 'ج12.50',
              'type': 'registration',
              'payment_type': 'fixed',
              'levels': [],
              'affiliates': []
            },
            'has_more': false
          }
        };
    /* the wallet's own screen reads wallet/summary, not the Explore tab's provider */
    walletSummaryFetcher = (q) async => {
          'statusCode': 200,
          'body': {
            'wallet_balance': 928.5,
            'currency': 'ج',
            'points': 12,
            'points_value': 'ج1.20'
          }
        };
    addTearDown(() => walletSummaryFetcher = null);
    /* the ads screen reads its own loader now: my campaigns lives in ads_campaigns_screen */
    adsCampaignsLoader = () async => AdsCampaigns([
          {'campaign_id': 7, 'campaign_title': 'حملة تجريبية', 'status': 'active'}
        ], const AdsPricing({}));
    addTearDown(() => adsCampaignsLoader = fetchAdsCampaigns);
    debugCampaignsLoader = () async => {
          'campaigns': [
            {
              'campaign_id': 7,
              'campaign_title': 'حملة تجريبية',
              'campaign_is_active': true
            }
          ],
          'wallet_balance_formatted': 'ج10.00'
        };
    addTearDown(() {
      debugPostLoader = null;
      debugReelsApi = null;
      debugNotificationsApi = null;
      debugForumsApi = null;
      meritsFetcher = origMerits;
      affiliatesFetcher = origAffiliates;
      debugCampaignsLoader = null;
    });
    final items = [
      n('react_love', 'A', 'https://x.test/posts/28'),
      n('comment', 'B', 'https://x.test/posts/24?notify_id=comment_3'),
      n('react_love', 'R', 'https://x.test/posts/77'),
      n('comment', 'C', 'https://x.test/posts/77?notify_id=comment_31'),
      n('react_love', 'G', 'https://x.test/posts/404'),
      n('react_like', 'P', 'https://x.test/photos/3', nodeType: 'photo'),
      n('comment', 'PC', 'https://x.test/photos/5?notify_id=comment_9',
          nodeType: 'photo'),
      n('react_like', 'PN', 'https://x.test/photos/4', nodeType: 'photo'),
      n('react_like', 'PX', 'https://x.test/photos/6', nodeType: 'photo'),
      n('money_sent', 'W', 'https://x.test/wallet'),
      n('merit_sent', 'M', 'https://x.test'),
      n('forum_reply', 'F', 'https://x.test/forums/thread/12'),
      n('points_withdrawal_approved', 'PT',
          'https://x.test/settings/points/payments'),
      n('affiliates_withdrawal_declined', 'AF',
          'https://x.test/settings/affiliates/payments'),
      n('ads_campaign_approved', 'AD', 'https://x.test/ads'),
      n('group_join', 'GJ', 'https://x.test/groups/my-group',
          nodeType: 'group'),
      n('page_invitation', 'PG', 'https://x.test/pages/gone-page',
          nodeType: 'page'),
      n('group_invitation', 'GE', 'https://x.test/groups/boom',
          nodeType: 'group'),
    ];
    t.view.physicalSize = const Size(900, 4000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await mockNetworkImagesFor(() async {
      await t.pumpWidget(ProviderScope(
        overrides: [
          notificationsProvider.overrideWith((ref) async => items),
          postCommentsProvider('77').overrideWith((ref) async => [
                {
                  'comment_id': '30',
                  'text_plain': 'first',
                  'author_name': 'U1',
                  'replies': '0'
                },
                {
                  'comment_id': '31',
                  'text_plain': 'target',
                  'author_name': 'U2',
                  'replies': '0'
                },
              ]),
          postCommentsProvider('24').overrideWith((ref) async => []),
          walletProvider.overrideWith((ref) async => <String, dynamic>{
                'wallet_enabled': true,
                'balance': 928.5,
                'balance_formatted': 'ج928.50',
                'pin_set': true,
                'transfer': {
                  'enabled': true,
                  'max': 5,
                  'max_formatted': 'ج5.00'
                },
                'convert_sources': const [],
                'transactions': const [],
                'points_log': const [],
              }),
          pointsProvider.overrideWith((ref) async => <String, dynamic>{
                'points': 150187,
                'points_per_currency': 100,
                'money_value': 1501.87,
                'money_value_formatted': 'ج1,501.87',
                'daily_limit': 1000,
                'remaining_today': 945,
                'rules': const [],
                'transfer_to_wallet': true,
                'withdraw': const {'enabled': false},
                'withdrawals': const [],
                'transactions': const [],
              }),
        ],
        child: MaterialApp.router(
            routerConfig: RouterConfig(
          routeInformationProvider: PlatformRouteInformationProvider(
              initialRouteInformation: RouteInformation(uri: Uri.parse('/'))),
          routeInformationParser: _P(),
          routerDelegate: _D(),
          backButtonDispatcher: RootBackButtonDispatcher(),
        )),
      ));
      await t.pump();
      await t.pump(const Duration(milliseconds: 200));
      expect(find.byKey(const ValueKey('unread-dot')), findsNWidgets(18));

      // 1. reaction on a post -> real PostDetail with a real PostCard
      await t.tap(find.byKey(const ValueKey('notification-A')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(loaded, ['28']);
      expect(find.byType(PostDetailScreen), findsOneWidget);
      expect(find.byType(PostCard), findsOneWidget);
      expect(find.text('post body 28'), findsOneWidget);
      // back returns to the notification list (same tab), not elsewhere
      notificationsNavigatorKey.currentState!.pop();
      await t.pumpAndSettle();
      expect(find.byType(PostDetailScreen), findsNothing);
      expect(find.byType(NotificationsList), findsOneWidget);

      // 2. comment -> post plus comments sheet
      await t.tap(find.byKey(const ValueKey('notification-B')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
      await t.pump(const Duration(milliseconds: 600));
      expect(loaded.last, '24');
      expect(find.byType(BottomSheet), findsOneWidget);
      t.takeException();
      Navigator.of(t.element(find.byType(BottomSheet))).pop();
      await t.pump(const Duration(milliseconds: 600));
      notificationsNavigatorKey.currentState!.pop();
      await t.pump(const Duration(milliseconds: 400));
      expect(find.byType(NotificationsList), findsOneWidget);

      // 3. reel post -> the real ReelsScreen starts at that reel (it is not in the first page)
      await t.tap(find.byKey(const ValueKey('notification-R')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
      await t.pump(const Duration(milliseconds: 600));
      expect(find.byType(ReelsScreen), findsOneWidget);
      expect(find.byType(PostCard), findsNothing);
      expect(reelCalls.where((c) => c.startsWith('feed/post ')).toList(),
          ['feed/post {id: 77}']);
      expect(find.byKey(const ValueKey('reel-77')), findsOneWidget);
      t.takeException();
      notificationsNavigatorKey.currentState!.pop();
      await t.pump(const Duration(milliseconds: 400));

      // 3b. reel comment notification -> real reels screen plus comments sheet focused on that comment
      await t.tap(find.byKey(const ValueKey('notification-C')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
      await t.pump(const Duration(milliseconds: 600));
      await t.pump(const Duration(milliseconds: 600));
      expect(find.byType(ReelsScreen), findsOneWidget);
      expect(find.byType(BottomSheet), findsOneWidget);
      await t.pump(const Duration(milliseconds: 600));
      expect(
          t.getTopLeft(find.text('target')).dy <
              t.getTopLeft(find.text('first')).dy,
          true,
          reason: 'focused comment is listed first');
      expect(find.byKey(const ValueKey('focused-comment')), findsOneWidget);
      t.takeException();
      Navigator.of(t.element(find.byType(BottomSheet))).pop();
      await t.pump(const Duration(milliseconds: 600));
      notificationsNavigatorKey.currentState!.pop();
      await t.pump(const Duration(milliseconds: 400));
      expect(find.byType(NotificationsList), findsOneWidget);

      // 4. deleted / forbidden post -> honest unavailable state
      await t.tap(find.byKey(const ValueKey('notification-G')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(find.textContaining('Could not open this post'), findsOneWidget);
      /* back to the list, however many screens an earlier step left on the stack: the next tap
         must land on a notification row, not on a post screen still sitting above it */
      var guard = 0;
      while (find.byType(NotificationsList).evaluate().isNotEmpty &&
          find.byType(PostDetailScreen).evaluate().isNotEmpty &&
          guard++ < 4) {
        notificationsNavigatorKey.currentState!.pop();
        await t.pumpAndSettle();
      }
      expect(find.byType(PostDetailScreen), findsNothing,
          reason: 'the list is the top screen again');

      // 5. photo notification -> the photo viewer opens on that photo, not the post
      await t.tap(find.byKey(const ValueKey('notification-P')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      expect(spaceCalls.last, 'feed/photo/resolve {id: 3}');
      final g1 = t.widget<PhotoGalleryScreen>(find.byType(PhotoGalleryScreen));
      expect(g1.urls, ['https://example.com/p3.jpg']);
      expect(g1.initialIndex, 0);
      notificationsNavigatorKey.currentState!.pop();
      await t.pumpAndSettle();
      expect(find.byType(NotificationsList), findsOneWidget);

      // 5b. photo comment -> owning post with its comments sheet, focused comment requested
      await t.tap(find.byKey(const ValueKey('notification-PC')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
      await t.pump(const Duration(milliseconds: 600));
      expect(spaceCalls.last, 'feed/photo/resolve {id: 5, comment_id: 9}');
      expect(loaded.last, '24');
      expect(find.byType(BottomSheet), findsOneWidget);
      t.takeException();
      Navigator.of(t.element(find.byType(BottomSheet))).pop();
      await t.pump(const Duration(milliseconds: 600));
      notificationsNavigatorKey.currentState!.pop();
      await t.pump(const Duration(milliseconds: 400));

      // 5d. multi-photo post -> the viewer opens on the named photo and can swipe the rest
      await t.tap(find.byKey(const ValueKey('notification-PX')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      expect(spaceCalls.last, 'feed/photo/resolve {id: 6}');
      final g2 = t.widget<PhotoGalleryScreen>(find.byType(PhotoGalleryScreen));
      expect(g2.urls.length, 3);
      expect(g2.initialIndex, 1);
      notificationsNavigatorKey.currentState!.pop();
      await t.pump(const Duration(milliseconds: 400));
      expect(find.byType(NotificationsList), findsOneWidget);

      // 5c. photo gone -> honest not-available, no navigation
      await t.tap(find.byKey(const ValueKey('notification-PN')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(find.text('This photo is not available'), findsWidgets);
      expect(find.byType(NotificationsList), findsOneWidget);
      ScaffoldMessenger.of(t.element(find.byType(Scaffold).first))
          .clearSnackBars();
      await t.pump(const Duration(seconds: 1));

      // 6. group notification: slug resolved to id through the lookup, then the real space screen
      await t.tap(find.byKey(const ValueKey('notification-GJ')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      expect(
          spaceCalls.last, 'feed/space/resolve {type: group, name: my-group}');
      expect(find.byType(SpaceScreen), findsOneWidget);
      expect(t.widget<SpaceScreen>(find.byType(SpaceScreen)).id, '9');
      t.takeException();
      notificationsNavigatorKey.currentState!.pop();
      await t.pump(const Duration(milliseconds: 400));

      // 7. unknown page -> honest not-available; lookup failure -> neutral message; no navigation either way
      await t.tap(find.byKey(const ValueKey('notification-PG')));
      await t.pump();
      await t.pump(const Duration(seconds: 5));
      await t.pump(const Duration(milliseconds: 300));
      expect(
          spaceCalls.last, 'feed/space/resolve {type: page, name: gone-page}');
      expect(find.text('This page is not available'), findsWidgets);
      expect(find.byType(SpaceScreen), findsNothing);
      ScaffoldMessenger.of(t.element(find.byType(Scaffold).first))
          .clearSnackBars();
      await t.pump(const Duration(seconds: 1));
      await t.tap(find.byKey(const ValueKey('notification-GE')));
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      expect(spaceCalls.last, 'feed/space/resolve {type: group, name: boom}');
      expect(find.text('Could not open this notification'), findsWidgets);
      expect(find.byType(SpaceScreen), findsNothing);
      ScaffoldMessenger.of(t.element(find.byType(Scaffold).first))
          .clearSnackBars();
      await t.pump(const Duration(seconds: 1));

      // 8. wallet notice -> the wallet's own summary screen (Explore has no wallet tab: the site
      //    answers 400 for that filter, and the tab it landed on was a different page)
      await t.ensureVisible(find.byKey(const ValueKey('notification-W')));
      await t.pump();
      await t.tap(find.byKey(const ValueKey('notification-W')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
      expect(find.byType(WalletSummaryScreen), findsOneWidget);
      expect(find.byType(ExploreScreen), findsNothing);
      expect(find.textContaining('928'), findsWidgets,
          reason: 'the wallet screen loaded the balance it was given');
      notificationsNavigatorKey.currentState!.pop();
      await t.pumpAndSettle();

      // 9. merit notice -> the merits tab, in a screen of its own
      await t.ensureVisible(find.byKey(const ValueKey('notification-M')));
      await t.pump();
      await t.tap(find.byKey(const ValueKey('notification-M')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
      expect(find.byType(MeritsTab), findsOneWidget);
      expect(find.byType(ExploreScreen), findsNothing);
      notificationsNavigatorKey.currentState!.pop();
      await t.pumpAndSettle();

      // 10. forum reply -> the real thread screen with the thread header
      await t.ensureVisible(find.byKey(const ValueKey('notification-F')));
      await t.pump();
      await t.tap(find.byKey(const ValueKey('notification-F')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
      expect(find.byType(ThreadScreen), findsOneWidget);
      expect(find.text('أول موضوع'), findsOneWidget);
      notificationsNavigatorKey.currentState!.pop();
      await t.pumpAndSettle();

      // 11. points withdrawal result -> the points screen
      await t.ensureVisible(find.byKey(const ValueKey('notification-PT')));
      await t.pump();
      await t.tap(find.byKey(const ValueKey('notification-PT')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
      expect(find.byType(PointsScreen), findsOneWidget);
      notificationsNavigatorKey.currentState!.pop();
      await t.pumpAndSettle();

      // 12. affiliates withdrawal result -> the affiliates screen
      await t.ensureVisible(find.byKey(const ValueKey('notification-AF')));
      await t.pump();
      await t.tap(find.byKey(const ValueKey('notification-AF')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
      expect(find.byType(AffiliatesScreen), findsOneWidget);
      notificationsNavigatorKey.currentState!.pop();
      await t.pumpAndSettle();

      // 13. ads campaign result -> my campaigns screen with the campaign listed
      await t.ensureVisible(find.byKey(const ValueKey('notification-AD')));
      await t.pump();
      await t.tap(find.byKey(const ValueKey('notification-AD')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
      expect(find.byType(AdsCampaignsScreen), findsOneWidget);
      expect(find.byKey(const ValueKey('ads-campaign-7')), findsOneWidget);
      notificationsNavigatorKey.currentState!.pop();
      await t.pumpAndSettle();
      expect(find.byType(NotificationsList), findsOneWidget);

      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 11));
      t.takeException();
    });
  });
}
