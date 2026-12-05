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

/// First-load state of the home feed.
///
/// The feed used to render nothing below the composer until the first response landed, so opening
/// the app showed an empty page while the request was in flight. The screen now shows a loading row
/// until the first feed answer arrives, and keeps the empty and error states separate from it.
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

Future<void> _mount(WidgetTester t, FeedState state) async {
  t.view.physicalSize = const Size(800, 1400);
  t.view.devicePixelRatio = 2;
  addTearDown(t.view.reset);
  await t.pumpWidget(ProviderScope(
    overrides: [
      feedProvider.overrideWith(() => _Feed(state)),
      storiesProvider.overrideWith((ref) async => []),
      feedAdsProvider.overrideWithValue(const []),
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
    await t.pump(const Duration(milliseconds: 300));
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

  testWidgets('the feed shows a loading row until the first response lands', (t) async {
    await mockNetworkImagesFor(() async {
      await _mount(t, const FeedState(posts: [], loading: true));
      expect(find.byKey(const Key('feed_initial_loading')), findsOneWidget,
          reason: 'an empty page under the composer while loading reads as a broken feed');
      expect(find.byType(PostComposerBar), findsOneWidget, reason: 'the composer is not blocked by the loading row');
    });
    await _drain(t);
  });

  testWidgets('a loaded but genuinely empty feed shows no loading row', (t) async {
    await mockNetworkImagesFor(() async {
      await _mount(t, const FeedState(posts: [], loading: false));
      expect(find.byKey(const Key('feed_initial_loading')), findsNothing,
          reason: 'a finished, empty feed must not spin forever');
    });
    await _drain(t);
  });

  testWidgets('a failed first load shows the error, not the loading row', (t) async {
    await mockNetworkImagesFor(() async {
      await _mount(t, const FeedState(posts: [], loading: false, error: 'boom'));
      expect(find.byKey(const Key('feed_initial_loading')), findsNothing);
      expect(find.textContaining('boom'), findsOneWidget);
    });
    await _drain(t);
  });

  testWidgets('posts on screen mean no loading row', (t) async {
    await mockNetworkImagesFor(() async {
      await _mount(t, FeedState(posts: [for (var i = 1; i <= 4; i++) _post(i)], loading: false));
      expect(find.byKey(const Key('feed_initial_loading')), findsNothing);
      expect(find.byType(PostCard), findsWidgets);
    });
    await _drain(t);
  });
}
