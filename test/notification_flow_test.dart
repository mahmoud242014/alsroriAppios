import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_image_mock/network_image_mock.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:alsrori_app/providers/feed_provider.dart';
import 'package:alsrori_app/screens/feed/feed_screen.dart' show PostCard;
import 'package:alsrori_app/screens/feed/post_detail_screen.dart';
import 'package:alsrori_app/screens/feed/reels_screen.dart';
import 'package:alsrori_app/screens/feed/space_screen.dart';
import 'package:alsrori_app/screens/notifications/notifications_screen.dart';

Map<String, dynamic> n(String action, String name, String url, {String nodeType = 'post'}) =>
    {'action': action, 'name': name, 'message': 'x', 'url': url, 'seen': '0', 'node_type': nodeType, 'time': '2026-11-28 17:31:27', 'user_picture': ''};

class _P extends RouteInformationParser<int> {
  @override
  Future<int> parseRouteInformation(RouteInformation r) async => 0;
}

class _D extends RouterDelegate<int> with ChangeNotifier, PopNavigatorRouterDelegateMixin<int> {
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

  testWidgets('real Notifications screen: tap opens real PostDetail/PostCard, back returns to list; comment and reel targets; unavailable states', (t) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync().path,
    );
    final loaded = <String>[];
    debugPostLoader = (id) async {
      loaded.add(id);
      if (id == '404') throw 'gone';
      if (id == '77') return {'post_id': '77', 'post_type': 'reel', 'reel': {'source': 'x'}};
      return {
        'post_id': id, 'post_type': 'text', 'privacy': 'public', 'time': '2026-11-28 17:31:27',
        'text_plain': 'post body $id', 'post_author_name': 'Author $id', 'post_author_picture': 'https://example.com/a.jpg',
        'reactions_total_count': 2, 'comments': '1', 'shares': '0', 'photos': [],
      };
    };
    final spaceCalls = <String>[];
    debugNotificationsApi = (endpoint, q) async {
      spaceCalls.add('$endpoint ${q ?? {}}');
      final name = q?['name'];
      if (name == 'my-group') return {'statusCode': 200, 'body': {'data': {'type': 'group', 'id': '9'}}};
      if (name == 'gone-page') return {'statusCode': 404, 'body': {}};
      return {'statusCode': 500, 'body': {}};
    };
    final reelCalls = <String>[];
    Map<String, dynamic> reel(String id) => {'post_id': id, 'post_type': 'reel', 'reel': {'source': 'https://example.com/$id.mp4'}, 'time': '2026-11-28 17:31:27', 'post_author_name': 'R$id', 'reactions_total_count': 0, 'comments': '1', 'shares': '0'};
    debugReelsApi = (endpoint, q) async {
      reelCalls.add('$endpoint ${q ?? {}}');
      if (endpoint == 'feed/posts') return {'statusCode': 200, 'body': {'data': [reel('5'), reel('6')], 'has_more': false}};
      if (q?['id'] == '77') return {'statusCode': 200, 'body': {'data': reel('77')}};
      return {'statusCode': 404, 'body': {}};
    };    addTearDown(() {
      debugPostLoader = null;
      debugReelsApi = null;
      debugNotificationsApi = null;
    });
    final items = [
      n('react_love', 'A', 'https://x.test/posts/28'),
      n('comment', 'B', 'https://x.test/posts/24?notify_id=comment_3'),
      n('react_love', 'R', 'https://x.test/posts/77'),
      n('comment', 'C', 'https://x.test/posts/77?notify_id=comment_31'),
      n('react_love', 'G', 'https://x.test/posts/404'),
      n('react_like', 'P', 'https://x.test/photos/3', nodeType: 'photo'),
      n('group_join', 'GJ', 'https://x.test/groups/my-group', nodeType: 'group'),
      n('page_invitation', 'PG', 'https://x.test/pages/gone-page', nodeType: 'page'),
      n('group_invitation', 'GE', 'https://x.test/groups/boom', nodeType: 'group'),
    ];
    t.view.physicalSize = const Size(900, 4000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await mockNetworkImagesFor(() async {
      await t.pumpWidget(ProviderScope(
        overrides: [
          notificationsProvider.overrideWith((ref) async => items),
          postCommentsProvider('77').overrideWith((ref) async => [
                {'comment_id': '30', 'text_plain': 'first', 'author_name': 'U1', 'replies': '0'},
                {'comment_id': '31', 'text_plain': 'target', 'author_name': 'U2', 'replies': '0'},
              ]),
          postCommentsProvider('24').overrideWith((ref) async => []),
        ],
        child: MaterialApp.router(routerConfig: RouterConfig(
          routeInformationProvider: PlatformRouteInformationProvider(initialRouteInformation: RouteInformation(uri: Uri.parse('/'))),
          routeInformationParser: _P(),
          routerDelegate: _D(),
          backButtonDispatcher: RootBackButtonDispatcher(),
        )),
      ));
      await t.pump();
      await t.pump(const Duration(milliseconds: 200));
      expect(find.byKey(const ValueKey('unread-dot')), findsNWidgets(9));

      // 1. reaction on a post -> real PostDetail with a real PostCard
      await t.tap(find.textContaining('A x').first);
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(loaded, ['28']);
      expect(find.byType(PostDetailScreen), findsOneWidget);
      expect(find.byType(PostCard), findsOneWidget);
      expect(find.text('post body 28'), findsOneWidget);
      // back returns to the notification list (same tab), not elsewhere
      notificationsNavigatorKey.currentState!.pop();
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(find.byType(PostDetailScreen), findsNothing);
      expect(find.byType(NotificationsList), findsOneWidget);

      // 2. comment -> post plus comments sheet
      await t.tap(find.textContaining('B x').first);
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
      await t.tap(find.textContaining('R x').first);
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
      await t.pump(const Duration(milliseconds: 600));
      expect(find.byType(ReelsScreen), findsOneWidget);
      expect(find.byType(PostCard), findsNothing);
      expect(reelCalls.where((c) => c.startsWith('feed/post ')).toList(), ['feed/post {id: 77}']);
      expect(find.byKey(const ValueKey('reel-77')), findsOneWidget);
      t.takeException();
      notificationsNavigatorKey.currentState!.pop();
      await t.pump(const Duration(milliseconds: 400));

      // 3b. reel comment notification -> real reels screen plus comments sheet focused on that comment
      await t.tap(find.textContaining('C x').first);
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
      await t.pump(const Duration(milliseconds: 600));
      await t.pump(const Duration(milliseconds: 600));
      expect(find.byType(ReelsScreen), findsOneWidget);
      expect(find.byType(BottomSheet), findsOneWidget);
      await t.pump(const Duration(milliseconds: 600));
      expect(t.getTopLeft(find.text('target')).dy < t.getTopLeft(find.text('first')).dy, true, reason: 'focused comment is listed first');
      expect(find.byKey(const ValueKey('focused-comment')), findsOneWidget);
      t.takeException();
      Navigator.of(t.element(find.byType(BottomSheet))).pop();
      await t.pump(const Duration(milliseconds: 600));
      notificationsNavigatorKey.currentState!.pop();
      await t.pump(const Duration(milliseconds: 400));
      expect(find.byType(NotificationsList), findsOneWidget);

      // 4. deleted / forbidden post -> honest unavailable state
      await t.tap(find.textContaining('G x').first);
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(find.textContaining('Could not open this post'), findsOneWidget);
      notificationsNavigatorKey.currentState!.pop();
      await t.pump(const Duration(milliseconds: 400));

      // 5. no native screen (photo) -> message, no navigation
      await t.tap(find.textContaining('P x').first);
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(find.textContaining("can't be opened"), findsWidgets);
      expect(find.byType(NotificationsList), findsOneWidget);

      // 6. group notification: slug resolved to id through the lookup, then the real space screen
      await t.tap(find.textContaining('GJ x').first);
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      expect(spaceCalls.last, 'feed/space/resolve {type: group, name: my-group}');
      expect(find.byType(SpaceScreen), findsOneWidget);
      expect(t.widget<SpaceScreen>(find.byType(SpaceScreen)).id, '9');
      t.takeException();
      notificationsNavigatorKey.currentState!.pop();
      await t.pump(const Duration(milliseconds: 400));

      // 7. unknown page -> honest not-available; lookup failure -> neutral message; no navigation either way
      await t.tap(find.textContaining('PG x').first);
      await t.pump();
      await t.pump(const Duration(seconds: 5));
      await t.pump(const Duration(milliseconds: 300));
      expect(spaceCalls.last, 'feed/space/resolve {type: page, name: gone-page}');
      expect(find.text('This page is not available'), findsWidgets);
      expect(find.byType(SpaceScreen), findsNothing);
      ScaffoldMessenger.of(t.element(find.byType(Scaffold).first)).clearSnackBars();
      await t.pump(const Duration(seconds: 1));
      await t.tap(find.textContaining('GE x').first);
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      expect(spaceCalls.last, 'feed/space/resolve {type: group, name: boom}');
      expect(find.text('Could not open this notification'), findsWidgets);
      expect(find.byType(SpaceScreen), findsNothing);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 11));
      t.takeException();
    });
  });
    }
