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
import 'package:alsrori_app/screens/feed/feed_screen.dart';
import 'package:alsrori_app/widgets/ad_card.dart';

/// Home feed ad cadence against the site: the site restarts its counter on every loaded page,
/// so the same posts split into two pages carry a different number of campaign cards than one
/// page would. The screen has to read the page boundaries the provider records.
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
        'ads_free': false,
      };
}

class _R extends RootStackRouter {
  @override
  RouteType get defaultRouteType => const RouteType.material();
  @override
  List<AutoRoute> get routes => [
        AutoRoute(page: PageInfo('FeedRoute', builder: (_) => const FeedScreen()), path: '/', initial: true),
      ];
}

class _Feed extends FeedNotifier {
  _Feed(this._state);
  final FeedState _state;
  @override
  FeedState build() => _state;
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

const _ads = [
  {'id': 'a1', 'campaign_id': 1, 'advertiser_name': 'Shop', 'title': 'Ad one', 'text': 'fixture', 'image': ''},
  {'id': 'a2', 'campaign_id': 2, 'advertiser_name': 'Shop', 'title': 'Ad two', 'text': 'fixture', 'image': ''},
];

Future<int> _adCards(WidgetTester t, FeedState state) async {
  t.view.physicalSize = const Size(900, 6000);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(ProviderScope(
    overrides: [
      feedProvider.overrideWith(() => _Feed(state)),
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
  for (var i = 0; i < 6; i++) {
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 100)));
    await t.pump(const Duration(milliseconds: 200));
    t.takeException();
  }
  final n = find.byType(AdCard).evaluate().length;
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 12));
  t.takeException();
  return n;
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

  testWidgets('one page of 6 posts carries 2 campaign cards (after the 2nd and 5th)', (t) async {
    await mockNetworkImagesFor(() async {
      final n = await _adCards(t, FeedState(posts: [for (var i = 1; i <= 6; i++) _post(i)], loading: false, pageSizes: const [6]));
      expect(n, 2);
    });
  });

  testWidgets('the same 6 posts split 4 + 2 carry 2, because page 2 restarts the count', (t) async {
    await mockNetworkImagesFor(() async {
      final n = await _adCards(t, FeedState(posts: [for (var i = 1; i <= 6; i++) _post(i)], loading: false, pageSizes: const [4, 2]));
      expect(n, 2, reason: 'each page restarts the counter, so the page of 4 and the page of 2 each hold one card');
    });
  });

  testWidgets('a feed with no recorded page sizes falls back to one page', (t) async {
    await mockNetworkImagesFor(() async {
      final n = await _adCards(t, FeedState(posts: [for (var i = 1; i <= 6; i++) _post(i)], loading: false));
      expect(n, 2);
    });
  });
}
