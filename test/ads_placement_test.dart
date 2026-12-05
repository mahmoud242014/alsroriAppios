import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:network_image_mock/network_image_mock.dart';
import 'package:alsrori_app/providers/feed_provider.dart';
import 'package:alsrori_app/screens/feed/story_viewer_screen.dart';
import 'package:alsrori_app/widgets/full_screen_ad.dart';

Map group(String name) => {
      'name': name,
      'photo': 'https://example.com/avatar.jpg',
      'is_me': false,
      'items': [
        {'type': 'video', 'src': '', 'linkText': 'cap $name', 'media_id': 1},
        {'type': 'video', 'src': '', 'media_id': 2},
      ],
    };

const ad = {
  'advertiser_name': 'متجر الصرورية',
  'title': 'عرض خاص على جميع المنتجات هذا الأسبوع',
  'cta': 'تسوق الآن',
};

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized();
    await EasyLocalization.ensureInitialized();
    ByteData tj(List<int> b) => ByteData.sublistView(Uint8List.fromList(b));
    await (FontLoader('Tajawal')
          ..addFont(File('assets/fonts/Tajawal/Tajawal-Regular.ttf').readAsBytes().then(tj))
          ..addFont(File('assets/fonts/Tajawal/Tajawal-Bold.ttf').readAsBytes().then(tj)))
        .load();
    final mi = '${Platform.environment['HOME']}/alsrori/flutter335/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf';
    await (FontLoader('MaterialIcons')..addFont(File(mi).readAsBytes().then(tj))).load();
  });

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync().path,
    );
  });

  test('isAdsFreeUser reads ads_free (bool/1/"1") and not absent', () {
    expect(isAdsFreeUser({'ads_free': true}), true);
    expect(isAdsFreeUser({'ads_free': 1}), true);
    expect(isAdsFreeUser({'ads_free': '1'}), true);
    expect(isAdsFreeUser({'ads_free': false}), false);
    expect(isAdsFreeUser({'ads_free': null}), false);
    expect(isAdsFreeUser({}), false);
  });

  Widget app(Widget home, {List<Map> ads = const [], Locale loc = const Locale('ar', 'SA')}) => ProviderScope(
        overrides: [storiesAdsProvider.overrideWithValue(ads)],
        child: EasyLocalization(
          supportedLocales: const [Locale('ar', 'SA')],
          path: 'assets/translations',
          fallbackLocale: const Locale('ar', 'SA'),
          startLocale: loc,
          child: Builder(
              builder: (context) => MaterialApp(
                    locale: context.locale,
                    supportedLocales: context.supportedLocales,
                    localizationsDelegates: context.localizationDelegates,
                    theme: ThemeData(fontFamily: 'Tajawal'),
                    home: home,
                  )),
        ),
      );

  final groups = [group('A'), group('B'), group('C'), group('D')];

  testWidgets('stories + full screen ad: gestures, start index, close, timers, empty source, Arabic 320 px', (t) async {
    t.view.physicalSize = const Size(960, 1700);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await mockNetworkImagesFor(() async {
      // start at group 1 (B): with ads it sits at page 2 (the campaign group is spliced at index 1)
      await t.pumpWidget(app(StoryViewerScreen(initialGroup: 1, groups: groups), ads: const [ad]));
      await settle(t);
      expect(find.byKey(const Key('full_screen_ad')), findsNothing);
      expect(find.text('cap B'), findsOneWidget);

      // tap left side at item 0 -> back to previous page = the ad
      await t.tapAt(const Offset(40, 500));
      await settle(t);
      expect(find.byKey(const Key('full_screen_ad')), findsOneWidget);
      expect(find.text('متجر الصرورية'), findsOneWidget);
      await expectLater(find.byType(StoryViewerScreen), matchesGoldenFile('goldens/story_ad_ar.png'));

      // close = skip forward to D again
      await t.tap(find.byKey(const Key('ad_close')));
      await settle(t);
      expect(find.byKey(const Key('full_screen_ad')), findsNothing);
      expect(find.text('cap B'), findsOneWidget);

      // go back to the ad and let the 5 s auto-advance fire
      await t.tapAt(const Offset(40, 500));
      await settle(t);
      expect(find.byKey(const Key('full_screen_ad')), findsOneWidget);
      await t.pump(const Duration(seconds: 5));
      await settle(t);
      expect(find.byKey(const Key('full_screen_ad')), findsNothing);
      expect(find.text('cap B'), findsOneWidget);

      // leave with an ad timer running: dispose the viewer, no pending timer may remain
      await t.tapAt(const Offset(40, 500));
      await settle(t);
      expect(find.byKey(const Key('full_screen_ad')), findsOneWidget);
      await t.pumpWidget(app(const SizedBox()));
      await t.pump(const Duration(seconds: 6));

      // empty ad source: no ad pages at all
      await t.pumpWidget(app(StoryViewerScreen(initialGroup: 3, groups: groups)));
      await settle(t);
      expect(find.text('cap D'), findsOneWidget);
      await t.tapAt(const Offset(40, 500));
      await settle(t);
      expect(find.byKey(const Key('full_screen_ad')), findsNothing);
      expect(find.text('cap C'), findsOneWidget);
      await t.pumpWidget(app(const SizedBox()));

      // standalone full-screen ad, Arabic, 320 px logical width
      final photo = MemoryImage(File('test/fixtures/photo1.jpg').readAsBytesSync());
      await t.pumpWidget(app(Scaffold(body: FullScreenAd(
          ad: const {...ad, 'image': 'x/1'},
          onClose: _noop,
          onTap: _noop,
          imageBuilder: (_) => Image(image: photo, fit: BoxFit.cover)))));
      await t.runAsync(() => precacheImage(photo, t.element(find.byType(FullScreenAd))));
      await settle(t);
      await expectLater(find.byType(FullScreenAd), matchesGoldenFile('goldens/full_screen_ad_ar_320.png'));
      await t.pumpWidget(app(const SizedBox()));
      // the image cache manager (third party) schedules a 10 s cleanup timer; let it fire
      await t.pump(const Duration(seconds: 11));
    });
  });
}

void _noop() {}

/// Bounded pumps: story pages show an endless image spinner, so pumpAndSettle never ends.
Future<void> settle(WidgetTester t) async {
  await t.runAsync(() => Future.delayed(const Duration(milliseconds: 150)));
  for (var i = 0; i < 8; i++) {
    await t.pump(const Duration(milliseconds: 100));
    dynamic ex;
    while ((ex = t.takeException()) != null) {
      final m = ex.toString();
      if (!m.contains('MissingPluginException') && !m.contains('Future<HttpClientRequest>')) throw ex;
    }
  }
}
