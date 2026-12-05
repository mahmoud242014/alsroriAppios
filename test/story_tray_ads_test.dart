import 'dart:convert';
import 'dart:io';

import 'package:auto_route/auto_route.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_image_mock/network_image_mock.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/providers/feed_provider.dart';
import 'package:alsrori_app/providers/user_provider.dart';
import 'package:alsrori_app/routes/router.gr.dart' show StoryViewerRoute;
import 'package:alsrori_app/screens/feed/feed_screen.dart';
import 'package:alsrori_app/widgets/story_cards.dart';

/// Stories tray against the site: no ad interval, one sponsored story group per stories campaign,
/// spliced in at tray index 1 (right after the viewer's own story), or first when the tray is empty.
class _Disk extends AssetLoader {
  const _Disk();
  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async => Map<String, dynamic>.from(
      jsonDecode(await File('$path/${locale.languageCode}-${locale.countryCode}.json').readAsString()) as Map);
}

class _U extends UserNotifier {
  _U({this.adsFree = false});
  final bool adsFree;
  @override
  Map<String, dynamic> build() => {
        'user_id': '1',
        'user_fullname': 'Me',
        'user_picture': '',
        'user_live_messages_counter': '0',
        'ads_free': adsFree,
      };
}

class _R extends RootStackRouter {
  @override
  RouteType get defaultRouteType => const RouteType.material();
  @override
  List<AutoRoute> get routes => [
        AutoRoute(page: PageInfo('FeedRoute', builder: (_) => const FeedScreen()), path: '/', initial: true),
        AutoRoute(page: StoryViewerRoute.page, path: '/story-viewer'),
      ];
}

class _Feed extends FeedNotifier {
  @override
  FeedState build() => FeedState(posts: const [], loading: false);
}

Map group(String name, {bool me = false}) => {
      'name': name,
      'photo': '',
      'is_me': me,
      'items': [
        {'type': 'photo', 'src': '', 'linkText': 'cap $name', 'media_id': 1},
      ],
    };

const _ad = {
  'advertiser_name': 'Alsrori Shop',
  'title': 'Weekend offer',
  'cta': 'Shop now',
  'image': '',
};

Future<void> _mount(WidgetTester t, {List<Map> ads = const [_ad], bool adsFree = false}) async {
  t.view.physicalSize = const Size(900, 2400);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(ProviderScope(
    overrides: [
      feedProvider.overrideWith(_Feed.new),
      storiesProvider.overrideWith((ref) async => [group('Me', me: true), group('B'), group('C')]),
      storiesAdsProvider.overrideWithValue(ads),
      userProvider.overrideWith(() => _U(adsFree: adsFree)),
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
  for (var i = 0; i < 6; i++) {
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 100)));
    await t.pump(const Duration(milliseconds: 200));
    t.takeException();
  }
}

Future<void> _drain(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 12));
  t.takeException();
}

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

  test('the tray list splices the campaign at index 1, one entry per campaign', () {
    final entries = storyTrayEntries([group('Me', me: true), group('B'), group('C')], const [_ad]);
    expect(entries.length, 4);
    expect(entries[0]['is_me'], true);
    expect(entries[1]['is_ad'], true);
    expect(entries[2]['name'], 'B');
    expect(entries[3]['name'], 'C');
    expect(storyTrayEntries([group('Me', me: true)], const []).length, 1);
    final empty = storyTrayEntries(const [], const [_ad]);
    expect(empty.length, 1);
    expect(empty.first['is_ad'], true);
  });

  testWidgets('the tray shows the sponsored card at index 1 with its Sponsored label', (t) async {
    await mockNetworkImagesFor(() async {
      await _mount(t);
      expect(find.byType(StoryCardsRow), findsOneWidget);
      // card keys follow the entry index: create card at 0, then entries 0,1,2,3
      expect(find.byKey(const ValueKey('story-card-1')), findsOneWidget, reason: 'the sponsored entry is the second card');
      expect(find.text('Sponsored'), findsOneWidget);
      expect(find.text('Your story'), findsOneWidget);
      // exactly one sponsored card for 3 story groups
      expect(find.text('Sponsored'), findsOneWidget);
    });
    await _drain(t);
  });

  testWidgets('tapping the sponsored card opens the viewer on the ad page', (t) async {
    await mockNetworkImagesFor(() async {
      await _mount(t);
      await t.tap(find.byKey(const ValueKey('story-card-1')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const Key('full_screen_ad')), findsOneWidget);
      expect(find.text('Weekend offer'), findsWidgets);
    });
    await _drain(t);
  });

  testWidgets('an ads-free viewer gets no sponsored card', (t) async {
    await mockNetworkImagesFor(() async {
      await _mount(t, adsFree: true);
      expect(find.byType(StoryCardsRow), findsOneWidget);
      expect(find.text('Sponsored'), findsNothing);
      expect(find.byKey(const ValueKey('story-card-2')), findsOneWidget);
    });
    await _drain(t);
  });
}
