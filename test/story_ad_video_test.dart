import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:network_image_mock/network_image_mock.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';
import 'package:alsrori_app/providers/feed_provider.dart';
import 'package:alsrori_app/screens/feed/story_viewer_screen.dart';
import 'ad_video_test.dart' show RecPlayer;

class _Disk extends AssetLoader {
  const _Disk();
  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async => Map<String, dynamic>.from(
      jsonDecode(await File('$path/${locale.languageCode}-${locale.countryCode}.json').readAsString()) as Map);
}

Map grp(String n) => {
      'name': n,
      'photo': 'https://example.com/a.jpg',
      'is_me': false,
      'items': [
        {'type': 'photo', 'src': 'https://example.com/p.jpg', 'linkText': 'cap $n', 'media_id': 1}
      ],
    };

const _ad = {'advertiser_name': 'Acme', 'title': 'Offer', 'cta': 'Open', 'video': 'https://example.invalid/ad.mp4'};

/// pump, then drop only the offline image-cache noise (network is not available in tests).
Future<void> pp(WidgetTester t, Duration d) async {
  await t.pump(d);
  dynamic ex;
  while ((ex = t.takeException()) != null) {
    if (!ex.toString().contains('HttpClientRequest')) throw ex as Object;
  }
}

void main() {
  late RecPlayer fake;
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized();
    await EasyLocalization.ensureInitialized();
  });
  setUp(() {
    fake = RecPlayer();
    VideoPlayerPlatform.instance = fake;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync().path,
    );
  });

  Widget app(Widget home) => ProviderScope(
        overrides: [storiesAdsProvider.overrideWithValue(const [_ad])],
        child: EasyLocalization(
          supportedLocales: const [Locale('en', 'US')],
          path: 'assets/translations',
          assetLoader: const _Disk(),
          fallbackLocale: const Locale('en', 'US'),
          startLocale: const Locale('en', 'US'),
          child: Builder(
              builder: (context) => MaterialApp(
                    locale: context.locale,
                    supportedLocales: context.supportedLocales,
                    localizationsDelegates: context.localizationDelegates,
                    home: home,
                  )),
        ),
      );

  // 3 groups + one stories campaign -> pages: g0 ad g1 g2 ; start on g0 (page 0), go next to the ad.
  testWidgets('story ad video: plays only on the ad page, pauses when a route covers it, resumes on uncover, disposes on leave', (t) async {
    await mockNetworkImagesFor(() async {
      await t.pumpWidget(app(StoryViewerScreen(initialGroup: 0, groups: [grp('A'), grp('B'), grp('C')])));
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 200)));
      for (var i = 0; i < 8; i++) {
        await t.runAsync(() => Future.delayed(const Duration(milliseconds: 150)));
        await pp(t, const Duration(milliseconds: 100));
      }
      // viewer shows group A: its offscreen neighbor ad is not built, no player
      expect(fake.urls, isEmpty);

      // swipe to the ad page (page transition)
      await t.fling(find.byType(PageView), const Offset(-600, 0), 2000);
      await pp(t, const Duration(milliseconds: 100));
      await pp(t, const Duration(milliseconds: 400));
      expect(fake.urls.length, 1);
      expect(fake.playingNow.length, 1);

      // a route (e.g. CTA in-app browser) pushed on top: video must pause
      final nav = Navigator.of(t.element(find.byType(PageView)));
      nav.push(MaterialPageRoute(builder: (_) => const Scaffold(body: Text('covering'))));
      await t.pump();
      await pp(t, const Duration(milliseconds: 400));
      expect(find.text('covering'), findsOneWidget);
      expect(fake.playingNow, isEmpty);
      expect(fake.urls.length, 1); // paused, same player

      // uncover: plays again
      nav.pop();
      await t.pump();
      await pp(t, const Duration(milliseconds: 400));
      expect(fake.playingNow.length, 1);

      // swipe back to group A: ad page leaves, player disposed
      await t.fling(find.byType(PageView), const Offset(600, 0), 2000);
      await pp(t, const Duration(milliseconds: 100));
      await pp(t, const Duration(milliseconds: 600));
      expect(fake.playingNow, isEmpty);
      await t.pumpWidget(app(const SizedBox()));
      await pp(t, const Duration(seconds: 12));
    });
  });
}
