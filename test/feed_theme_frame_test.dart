import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:auto_route/auto_route.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/common/themes.dart';
import 'package:alsrori_app/providers/feed_provider.dart';
import 'package:alsrori_app/providers/user_provider.dart';
import 'package:alsrori_app/screens/feed/feed_screen.dart';

import 'support/app_fonts.dart';

/// The home feed as the phone draws it, in both themes: the screen the owner opens first.
class _Disk extends AssetLoader {
  const _Disk();
  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async =>
      Map<String, dynamic>.from(jsonDecode(
          await File('$path/${locale.languageCode}-${locale.countryCode}.json')
              .readAsString()) as Map);
}

class _U extends UserNotifier {
  @override
  Map<String, dynamic> build() => {
        'user_id': '1',
        'user_fullname': 'Mahmoud Ali',
        'user_name': 'mahmoud',
        'user_picture': '',
        'user_live_messages_counter': '0',
        'user_live_notifications_counter': '2',
        'ads_free': false,
      };
}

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
  _Feed(this._state);
  final FeedState _state;
  @override
  FeedState build() => _state;
}

Map<String, dynamic> _post(int i) => {
      'post_id': '$i',
      'post_type': 'text',
      'privacy': 'public',
      'time': DateTime.now()
          .toUtc()
          .subtract(Duration(hours: i))
          .toString()
          .split('.')
          .first,
      'text_plain': i == 1
          ? 'أول منشور في الفيد، بنص عربي عادي بيتقري في الوضعين.'
          : 'منشور رقم $i — نص قصير.',
      'post_author_name': i == 1 ? 'Mahmoud Ali' : 'Nada Hany',
      'post_author_picture': '',
      'post_author_verified': i == 1,
      'reactions_total_count': i,
      'comments': '$i',
      'shares': '0',
    };

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({'x-lang': 'ar'});
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadAppFonts();
    await loadIconFont();
    await EasyLocalization.ensureInitialized();
  });

  Future<void> shot(WidgetTester t, {required bool dark, required String file}) async {
    t.view.physicalSize = const Size(412 * 2, 892 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
      overrides: [
        feedProvider.overrideWith(() =>
            _Feed(FeedState(posts: [for (var i = 1; i <= 4; i++) _post(i)], loading: false, pageSizes: const [4]))),
        storiesProvider.overrideWith((ref) async => []),
        feedAdsProvider.overrideWithValue(const <Map>[]),
        userProvider.overrideWith(_U.new),
      ],
      child: EasyLocalization(
        supportedLocales: const [Locale('ar', 'SA')],
        path: 'assets/translations',
        assetLoader: const _Disk(),
        fallbackLocale: const Locale('ar', 'SA'),
        startLocale: const Locale('ar', 'SA'),
        child: Builder(builder: (c) {
          final router = _R();
          return RepaintBoundary(
            key: const ValueKey('frame'),
            child: MaterialApp.router(
              debugShowCheckedModeBanner: false,
              theme: appTheme(context: c, isDark: dark),
              locale: c.locale,
              supportedLocales: c.supportedLocales,
              localizationsDelegates: c.localizationDelegates,
              routerConfig: router.config(),
            ),
          );
        }),
      ),
    ));
    for (var i = 0; i < 8; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await t.pump(const Duration(milliseconds: 150));
      t.takeException();
    }
    /* a plugin that asks for a temporary directory has no implementation in a test binding; the
       frame itself is already drawn, so the notice is cleared and the picture is saved */
    t.takeException();
    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File(file).writeAsBytes(bytes!.buffer.asUint8List());
    });
    /* the feed polls on a timer: the tree is torn down and the timer given time to end before the
       test finishes, or the binding reports it as still pending */
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 12));
    t.takeException();
  }

  testWidgets('the feed, dark', (t) async {
    await shot(t, dark: true, file: '/downloads/feed_dark.png');
  });

  testWidgets('the feed, light', (t) async {
    await shot(t, dark: false, file: '/downloads/feed_light.png');
  });
}
