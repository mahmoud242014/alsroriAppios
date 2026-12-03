import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:auto_route/auto_route.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_image_mock/network_image_mock.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';
import 'package:alsrori_app/providers/feed_provider.dart';
import 'package:alsrori_app/providers/user_provider.dart';
import 'package:alsrori_app/providers/system_provider.dart';
import 'package:alsrori_app/routes/router.gr.dart';
import 'package:alsrori_app/screens/feed/post_detail_screen.dart';
import 'package:alsrori_app/screens/feed/reels_screen.dart';
import 'package:alsrori_app/screens/feed/videos_screen.dart';
import 'package:alsrori_app/screens/main/main_screen.dart';
import 'package:alsrori_app/widgets/photo_gallery.dart';
import 'package:alsrori_app/widgets/tab_navigator.dart' show homeNavigatorKey, TabNavigator, debugMediaRoutesAlive, mediaRouteOnScreen;
import 'package:alsrori_app/screens/notifications/notifications_screen.dart' show notificationsNavigatorKey;
import 'package:alsrori_app/widgets/photo_grid.dart';
import 'dart:typed_data';
import 'reels_lifecycle_test.dart' show FakePlayer;

class _Disk extends AssetLoader {
  const _Disk();
  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async => Map<String, dynamic>.from(
      jsonDecode(await File('$path/${locale.languageCode}-${locale.countryCode}.json').readAsString()) as Map);
}

class _U extends UserNotifier {
  @override
  Map<String, dynamic> build() => {
        'user_id': '1',
        'user_fullname': 'Me',
        'user_picture': 'https://example.com/a.jpg',
        'session_onesignal_user_id': 'test',
        'user_live_messages_counter': '0',
        'user_live_notifications_counter': '0',
      };
}

Map<String, dynamic> _post(String id, String type, Map<String, dynamic> extra) => {
      'post_id': id,
      'post_type': type,
      'privacy': 'public',
      'time': DateTime.now().toUtc().subtract(const Duration(hours: 3)).toString().split('.').first,
      'text_plain': 'post $id',
      'post_author_name': 'Mahmoud Ali',
      'post_author_picture': 'https://example.com/avatar.jpg',
      'reactions_total_count': 0,
      'comments': '0',
      'shares': '0',
      ...extra,
    };

class _Feed extends FeedNotifier {
  @override
  FeedState build() => FeedState(posts: [
        _post('1', 'photos', {'photos': [{'source': 'https://example.com/p1.jpg'}, {'source': 'https://example.com/p2.jpg'}]}),
        _post('2', 'video', {'video': {'source': 'https://example.invalid/v.mp4', 'thumbnail': ''}}),
        _post('3', 'reel', {'reel': {'source': 'https://example.invalid/r.mp4', 'thumbnail': ''}}),
      ]);
}

Widget _stand(String n) => Scaffold(body: Center(child: Text(n)));

Widget _grid(String tag) => Scaffold(
    body: ListView(children: [
      Text('grid $tag'),
      SizedBox(
          height: 200,
          child: PostPhotosGrid(
              photos: const [{'source': 'https://example.com/p1.jpg'}, {'source': 'https://example.com/p2.jpg'}],
              photoBuilder: (u) => Container(color: Colors.teal),
              galleryProvider: (_) => MemoryImage(Uint8List.fromList(List<int>.filled(8, 0))))),
    ]));

/* Notifications tab: its own TabNavigator, like the app. */
Widget _notifTab() => TabNavigator(navigatorKey: notificationsNavigatorKey, root: (_) => _grid('notif'));

/* Settings (Account) tab: a plain nested Navigator, like the AutoRouter the Profile tab uses. */
Widget _settingsTab() => Navigator(onGenerateRoute: (_) => MaterialPageRoute(builder: (_) => _grid('settings')));

class _R extends RootStackRouter {
  @override
  RouteType get defaultRouteType => const RouteType.material();
  @override
  List<AutoRoute> get routes => [
        AutoRoute(page: MainRoute.page, path: '/', initial: true, children: [
          AutoRoute(page: FeedRoute.page, path: 'feed', initial: true),
          AutoRoute(page: PageInfo('ChatsRoute', builder: (_) => _stand('chats')), path: 'chats'),
          AutoRoute(page: PageInfo('NotificationsRoute', builder: (_) => _notifTab()), path: 'notifications'),
          AutoRoute(page: PageInfo('ContactsRouter', builder: (_) => _stand('contacts')), path: 'contacts'),
          AutoRoute(page: PageInfo('SettingsRouter', builder: (_) => _settingsTab()), path: 'settings'),
        ]),
      ];
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized();
    await EasyLocalization.ensureInitialized();
  });

  testWidgets('real MainScreen + FeedScreen: photo, Watch video and post Reels opened from the feed hide the shell dock; back restores it; Videos list and profile-like screens keep it', (t) async {
    VideoPlayerPlatform.instance = FakePlayer();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync().path,
    );
    t.view.physicalSize = const Size(540, 1600);
    t.view.devicePixelRatio = 1.5;
    addTearDown(t.view.reset);
    await mockNetworkImagesFor(() async {
      final shot = GlobalKey();
      final router = _R();
      await t.pumpWidget(ProviderScope(
        overrides: [
          feedProvider.overrideWith(_Feed.new),
          storiesProvider.overrideWith((ref) async => []),
          userProvider.overrideWith(_U.new),
          systemProvider.overrideWithValue(const {'chat_heartbeat': '3600'}),
        ],
        child: EasyLocalization(
          supportedLocales: const [Locale('en', 'US')],
          path: 'assets/translations',
          assetLoader: const _Disk(),
          fallbackLocale: const Locale('en', 'US'),
          startLocale: const Locale('en', 'US'),
          child: Builder(
            builder: (c) => RepaintBoundary(
              key: shot,
              child: MaterialApp.router(
                locale: c.locale,
                supportedLocales: c.supportedLocales,
                localizationsDelegates: c.localizationDelegates,
                routerConfig: router.config(),
              ),
            ),
          ),
        ),
      ));
      Future<void> settle() async {
        for (var i = 0; i < 6; i++) {
          await t.runAsync(() => Future.delayed(const Duration(milliseconds: 100)));
          await t.pump(const Duration(milliseconds: 300));
          final e = t.takeException();
          if (e != null) debugPrint('EXC ${e.toString().split("\n").first}');
        }
      }

      Future<void> snap(String n) => t.runAsync(() async {
            final b = shot.currentContext!.findRenderObject() as RenderRepaintBoundary;
            final d = await (await b.toImage(pixelRatio: 1)).toByteData(format: ui.ImageByteFormat.png);
            File('/downloads/main_$n.png').writeAsBytesSync(d!.buffer.asUint8List());
          });

      await settle();
      debugPrint('TEXTS ${t.widgetList<Text>(find.byType(Text)).map((x) => x.data).take(15).join('|')} MAIN ${find.byType(MainScreen).evaluate().length}');
      expect(find.byType(FloatingDock), findsOneWidget, reason: 'bar on the feed');
      expect(find.byKey(const Key('photo_tile_0')), findsOneWidget);
      await snap('feed');

      Future<void> openAndBack(Finder tap, Type screen, String n) async {
        debugPrint('FIND $n ${tap.evaluate().length}');
        await t.ensureVisible(tap);
        await t.pump(const Duration(milliseconds: 300));
        await t.tap(tap, warnIfMissed: true);
        await settle();
        expect(find.byType(screen), findsOneWidget, reason: '$n opened');
        expect(find.byType(FloatingDock), findsNothing, reason: '$n: no shell dock over it');
        await snap(n);
        homeNavigatorKey.currentState!.pop();
        await settle();
        expect(find.byType(FloatingDock), findsOneWidget, reason: '$n: back restores the bar');
      }

      await openAndBack(find.byKey(const Key('photo_tile_0')), PhotoGalleryScreen, 'photo');
      await openAndBack(find.byKey(const ValueKey('post-video-2')), WatchScreen, 'watch');
      await openAndBack(find.byKey(const ValueKey('post-video-3')), ReelsScreen, 'reels');
      /* other tabs: media opened from their own navigators hides the shell dock too */
      Future<void> tabCheck(DockItem item, String tag, {bool detail = false}) async {
        dockSelect(item);
        await settle();
        expect(find.text('grid $tag'), findsOneWidget, reason: '$tag tab shown');
        expect(find.byType(FloatingDock), findsOneWidget, reason: '$tag tab keeps the bar');
        if (detail) {
          notificationsNavigatorKey.currentState!.push(MaterialPageRoute(
              builder: (_) => PostDetailScreen(postId: '9', loader: (_) async => _post('9', 'photos', {'photos': [{'source': 'https://example.com/d1.jpg'}]}))));
          await settle();
          expect(find.byType(PostDetailScreen), findsOneWidget);
          expect(find.byType(FloatingDock), findsOneWidget, reason: 'post detail itself keeps the bar');
        }
        final tile = find.byKey(const Key('photo_tile_0')).last;
        await t.tap(tile);
        await settle();
        expect(find.byType(PhotoGalleryScreen), findsOneWidget, reason: '$tag photo opened');
        expect(find.byType(FloatingDock), findsNothing, reason: '$tag${detail ? ' post detail' : ''}: no shell dock over the photo');
        await snap('tab_$tag${detail ? '_detail' : ''}');
        Navigator.of(t.element(find.byType(PhotoGalleryScreen))).pop();
        await settle();
        expect(find.byType(FloatingDock), findsOneWidget, reason: '$tag back restores the bar');
        if (detail) {
          notificationsNavigatorKey.currentState!.pop();
          await settle();
        }
      }

      await tabCheck(DockItem.notifications, 'notif');
      await tabCheck(DockItem.notifications, 'notif', detail: true);
      await tabCheck(DockItem.account, 'settings');
      /* a media route left open in a retained tab must not hide the dock of the tab on screen */
      final alive0 = debugMediaRoutesAlive;
      dockSelect(DockItem.notifications);
      await settle();
      await t.tap(find.byKey(const Key('photo_tile_0')).last);
      await settle();
      expect(find.byType(PhotoGalleryScreen), findsOneWidget);
      expect(find.byType(FloatingDock), findsNothing, reason: 'open on notifications: hidden');
      expect(debugMediaRoutesAlive, alive0 + 1);
      dockSelect(DockItem.home);
      await settle();
      expect(find.byType(FloatingDock), findsOneWidget, reason: 'switched to home while media is open on notifications: bar shown');
      await snap('switch_home');
      dockSelect(DockItem.account);
      await settle();
      expect(find.byType(FloatingDock), findsOneWidget, reason: 'settings tab: bar shown');
      dockSelect(DockItem.notifications);
      await settle();
      expect(find.byType(PhotoGalleryScreen), findsOneWidget, reason: 'media still open on return');
      expect(find.byType(FloatingDock), findsNothing, reason: 'back on notifications: hidden again');
      Navigator.of(t.element(find.byType(PhotoGalleryScreen))).pop();
      await settle();
      expect(find.byType(FloatingDock), findsOneWidget, reason: 'popped: bar back');
      expect(debugMediaRoutesAlive, alive0, reason: 'count balanced');
      dockSelect(DockItem.home);
      await settle();
      expect(find.byType(FloatingDock), findsOneWidget, reason: 'switching back to home keeps the bar');
      expect(find.byKey(const Key('photo_tile_0')), findsOneWidget);

      /* a reel opened on the app root (post detail) while the shell exists: no empty band for a dock */
      final ctx = t.element(find.byType(MainScreen));
      Navigator.of(ctx, rootNavigator: true).push(MaterialPageRoute(
          builder: (_) => PostDetailScreen(postId: '3', loader: (_) async => {'post_type': 'reel', 'reel': {'source': 'x'}})));
      await settle();
      expect(find.byType(PostDetailScreen), findsOneWidget);
      expect(find.byType(ReelsScreen), findsOneWidget, reason: 'the real post detail opens the real reel player');
      final pad = t.widget<Padding>(find.byKey(const Key('reels_dock_reserve')));
      expect(pad.padding, EdgeInsets.zero, reason: 'root-opened reels reserve no dock space');
      Navigator.of(ctx, rootNavigator: true).pop();
      await settle();
      /* a reel opened by the dock Reels button inside the home tab keeps its reserve */
      dockSelect(DockItem.reels);
      await settle();
      final pad2 = t.widget<Padding>(find.byKey(const Key('reels_dock_reserve')));
      expect((pad2.padding as EdgeInsets).bottom, 0, reason: 'dock-selected reels fill the screen');
      expect(find.byType(FloatingDock), findsNothing, reason: 'dock hidden on reels');
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 12));
      t.takeException();
    });
  });
}
