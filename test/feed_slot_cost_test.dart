import 'dart:convert';
import 'dart:io';

import 'package:auto_route/auto_route.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_image_mock/network_image_mock.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/providers/feed_provider.dart';
import 'package:alsrori_app/providers/user_provider.dart';
import 'package:alsrori_app/screens/feed/feed_screen.dart';

/// Speed measurement for the home feed's item 0 (composer bar + story tray) and the ad slots.
///
/// Uses the framework's own dirty-widget print to count rebuilds of the real FeedScreen, its story
/// tray and its ad cards while the feed is scrolled, so a hidden per-frame or per-second rebuild
/// shows up as a number instead of a guess.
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
        'user_picture': '',
        'user_live_messages_counter': '0',
      };

  void put(String key, Object? value) => state = {...state, key: value};
}

Map<String, dynamic> _post(int i) => {
      'post_id': '$i',
      'post_type': 'text',
      'privacy': 'public',
      'time': DateTime.now().toUtc().subtract(const Duration(hours: 3)).toString().split('.').first,
      'text_plain': 'post $i',
      'post_author_name': 'Me',
      'post_author_picture': '',
      'reactions_total_count': 0,
      'comments': '0',
      'shares': '0',
    };

/// FeedScreen hosts its own TabNavigator, so it needs a Router above it.
class _R extends RootStackRouter {
  @override
  RouteType get defaultRouteType => const RouteType.material();
  @override
  List<AutoRoute> get routes => [
        AutoRoute(
            page: PageInfo('FeedRoute', builder: (_) => const FeedScreen()),
            path: '/',
            initial: true),
      ];
}

class _Feed extends FeedNotifier {
  @override
  FeedState build() => FeedState(posts: [for (var i = 1; i <= 14; i++) _post(i)]);
}

const _ads = [
  {'id': 'a1', 'campaign_id': 1, 'advertiser_name': 'Shop', 'title': 'Ad one', 'text': 'fixture', 'image': ''},
  {'id': 'a2', 'campaign_id': 2, 'advertiser_name': 'Shop', 'title': 'Ad two', 'text': 'fixture', 'image': ''},
];

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized();
    await EasyLocalization.ensureInitialized();
  });

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync().path,
    );
  });

  testWidgets('scrolling the home feed does not rebuild the screen, the story tray or the ad cards',
      (t) async {
    t.view.physicalSize = const Size(800, 1400);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final log = <String>[];
    final original = debugPrint;
    await mockNetworkImagesFor(() async {
      await t.pumpWidget(ProviderScope(
        overrides: [
          feedProvider.overrideWith(_Feed.new),
          storiesProvider.overrideWith((ref) async => []),
          feedAdsProvider.overrideWithValue(List<Map>.from(_ads)),
          userProvider.overrideWith(_U.new),
        ],
        child: EasyLocalization(
          supportedLocales: const [Locale('en', 'US')],
          path: 'assets/translations',
          assetLoader: const _Disk(),
          fallbackLocale: const Locale('en', 'US'),
          startLocale: const Locale('en', 'US'),
          child: Builder(builder: (c) {
            final router = _R();
            return MaterialApp.router(
              locale: c.locale,
              supportedLocales: c.supportedLocales,
              localizationsDelegates: c.localizationDelegates,
              routerConfig: router.config(),
            );
          }),
        ),
      ));
      for (var i = 0; i < 10; i++) {
        await t.runAsync(() => Future.delayed(const Duration(milliseconds: 100)));
        await t.pump(const Duration(milliseconds: 300));
        t.takeException();
      }
      expect(find.byType(Scrollable), findsWidgets, reason: 'the feed list is mounted');
      /* count only what the scroll costs, not the first mount */
      debugPrint = (String? m, {int? wrapWidth}) => log.add(m ?? '');
      debugPrintRebuildDirtyWidgets = true;
      final scroll = t
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position;
      for (var i = 0; i < 3; i++) {
        scroll.jumpTo(scroll.pixels + 1200);
        await t.pump();
      }
      await t.pump(const Duration(milliseconds: 100));
      debugPrintRebuildDirtyWidgets = false;
      debugPrint = original;
    });
    int count(String name) => log.where((l) => l.contains(name)).length;
    final screen = count('FeedScreen');
    final tray = count('StoryTray');
    final ad = count('AdCard');
    // ignore: avoid_print
    print('FEEDSLOTCOST feed_screen=$screen story_tray=$tray ad_card=$ad total_rebuilds=${log.length}');
    expect(ad, lessThanOrEqualTo(4), reason: 'an ad card rebuilding on every scroll frame is wasted work');
    expect(tray, lessThanOrEqualTo(2), reason: 'the story tray must not rebuild while posts scroll');
    expect(screen, lessThanOrEqualTo(2), reason: 'scrolling must not rebuild the whole feed screen');
    /* the feed's own timers outlive the assertions; drain them so the framework is clean */
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 12));
    t.takeException();
  });

  testWidgets('a change to an unrelated user field does not rebuild the feed screen', (t) async {
    t.view.physicalSize = const Size(800, 1400);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final user = _U();
    final log = <String>[];
    final original = debugPrint;
    await mockNetworkImagesFor(() async {
      await t.pumpWidget(ProviderScope(
        overrides: [
          feedProvider.overrideWith(_Feed.new),
          storiesProvider.overrideWith((ref) async => []),
          feedAdsProvider.overrideWithValue(List<Map>.from(_ads)),
          userProvider.overrideWith(() => user),
        ],
        child: EasyLocalization(
          supportedLocales: const [Locale('en', 'US')],
          path: 'assets/translations',
          assetLoader: const _Disk(),
          fallbackLocale: const Locale('en', 'US'),
          startLocale: const Locale('en', 'US'),
          child: Builder(builder: (c) {
            final router = _R();
            return MaterialApp.router(
              locale: c.locale,
              supportedLocales: c.supportedLocales,
              localizationsDelegates: c.localizationDelegates,
              routerConfig: router.config(),
            );
          }),
        ),
      ));
      for (var i = 0; i < 10; i++) {
        await t.runAsync(() => Future.delayed(const Duration(milliseconds: 100)));
        await t.pump(const Duration(milliseconds: 300));
        t.takeException();
      }
      expect(find.byType(FeedScreen), findsOneWidget);
      debugPrint = (String? m, {int? wrapWidth}) => log.add(m ?? '');
      debugPrintRebuildDirtyWidgets = true;
      user.put('wallet_balance', '999');
      await t.pump();
      final unrelated = log.where((l) => l.contains('FeedScreen')).length;
      log.clear();
      user.put('user_live_messages_counter', '4');
      await t.pump();
      final counter = log.where((l) => l.contains('FeedScreen')).length;
      debugPrintRebuildDirtyWidgets = false;
      debugPrint = original;
      // ignore: avoid_print
      print('FEEDSELECT unrelated=$unrelated counter=$counter');
      expect(unrelated, 0, reason: 'a wallet change must not rebuild the whole feed');
      expect(counter, greaterThanOrEqualTo(1), reason: 'the message badge still updates');
    });
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 12));
    t.takeException();
  });

  testWidgets('reacting on one card rebuilds that card, not its siblings', (t) async {
    t.view.physicalSize = const Size(800, 1400);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    PostCard.reactRequest = (id, r) async => 200;
    final log = <String>[];
    final original = debugPrint;
    await mockNetworkImagesFor(() async {
      await t.pumpWidget(ProviderScope(
        overrides: [
          feedProvider.overrideWith(_Feed.new),
          storiesProvider.overrideWith((ref) async => []),
          feedAdsProvider.overrideWithValue(const <Map>[]),
          userProvider.overrideWith(_U.new),
        ],
        child: EasyLocalization(
          supportedLocales: const [Locale('en', 'US')],
          path: 'assets/translations',
          assetLoader: const _Disk(),
          fallbackLocale: const Locale('en', 'US'),
          startLocale: const Locale('en', 'US'),
          child: Builder(builder: (c) {
            final router = _R();
            return MaterialApp.router(
              locale: c.locale,
              supportedLocales: c.supportedLocales,
              localizationsDelegates: c.localizationDelegates,
              routerConfig: router.config(),
            );
          }),
        ),
      ));
      for (var i = 0; i < 10; i++) {
        await t.runAsync(() => Future.delayed(const Duration(milliseconds: 100)));
        await t.pump(const Duration(milliseconds: 300));
        t.takeException();
      }
      final cards = find.byKey(const Key('post_react_button'));
      expect(cards.evaluate().length, greaterThan(1), reason: 'several cards are on screen');
      debugPrint = (String? m, {int? wrapWidth}) => log.add(m ?? '');
      debugPrintRebuildDirtyWidgets = true;
      await t.tap(cards.first);
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      debugPrintRebuildDirtyWidgets = false;
      debugPrint = original;
    });
    final cardBuilds = log.where((l) => l.contains('PostCard')).length;
    // ignore: avoid_print
    print('POSTREACT card_builds=$cardBuilds');
    expect(cardBuilds, lessThanOrEqualTo(2),
        reason: 'a reaction on one card must not rebuild every card on screen');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 12));
    t.takeException();
  });
}
