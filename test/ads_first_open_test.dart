// M44: placement ads arrive after the first frame; the first stories/reels open
// must still show them without reopening (first-open race fix).
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:network_image_mock/network_image_mock.dart';
import 'package:alsrori_app/providers/feed_provider.dart';
import 'package:alsrori_app/providers/user_provider.dart';
import 'package:alsrori_app/screens/feed/story_viewer_screen.dart';

class _Disk extends AssetLoader {
  const _Disk();
  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async => Map<String, dynamic>.from(
      jsonDecode(await File('$path/${locale.languageCode}-${locale.countryCode}.json').readAsString()) as Map);
}

/// Placement fetch simulator: starts empty (route still in flight), ads land later.
class LateAds extends Notifier<List<Map>> {
  @override
  List<Map> build() => const [];
  void deliver(List<Map> ads) => state = ads;
}

final lateAds = NotifierProvider<LateAds, List<Map>>(LateAds.new);

class _U extends UserNotifier {
  _U(this.free);
  final bool free;
  @override
  Map<String, dynamic> build() =>
      {'user_id': '1', 'user_name': 'mahmoud', 'user_fullname': 'Mahmoud', 'user_picture': '', 'ads_free': free};
}

Map grp(String n) => {
      'name': n,
      'photo': 'https://example.com/a.jpg',
      'is_me': false,
      'items': [
        {'type': 'photo', 'src': 'https://example.com/p.jpg', 'linkText': 'cap $n', 'media_id': 1}
      ],
    };

const _ad = {'advertiser_name': 'Acme', 'title': 'Late Offer', 'cta': 'Open', 'image': 'https://example.com/ad.jpg'};

Future<void> pp(WidgetTester t, Duration d) async {
  await t.pump(d);
  dynamic ex;
  while ((ex = t.takeException()) != null) {
    if (!ex.toString().contains('HttpClientRequest')) throw ex as Object;
  }
}

Future<void> ready(WidgetTester t, Finder f) async {
  for (var i = 0; i < 40; i++) {
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
    await t.pump();
    dynamic ex;
    while ((ex = t.takeException()) != null) {
      if (!ex.toString().contains('HttpClientRequest')) throw ex as Object;
    }
    if (f.evaluate().isNotEmpty) return;
  }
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

  Widget app(Widget home, {bool adsFree = false}) => ProviderScope(
        overrides: [
          storiesAdsProvider.overrideWith((ref) => ref.watch(lateAds)),
          userProvider.overrideWith(() => _U(adsFree)),
        ],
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

  testWidgets('listenPlacementAds delivers late ads to a mounted screen', (t) async {
    late BuildContext ctx;
    final seen = <List<Map>>[];
    await t.pumpWidget(app(Builder(builder: (c) {
      ctx = c;
      return const SizedBox(key: ValueKey('probe1'));
    })));
    await ready(t, find.byKey(const ValueKey('probe1')));
    final sub = listenPlacementAds(ctx, storiesAdsProvider, (ads) => seen.add(ads));
    expect(sub, isNotNull);
    ProviderScope.containerOf(ctx, listen: false).read(lateAds.notifier).deliver(const [_ad]);
    await pp(t, const Duration(milliseconds: 50));
    expect(seen.length, 1);
    expect(seen.single.single['title'], 'Late Offer');
    sub!.close();
  });

  testWidgets('listenPlacementAds applies the ads-free gate on updates', (t) async {
    late BuildContext ctx;
    final seen = <List<Map>>[];
    await t.pumpWidget(app(Builder(builder: (c) {
      ctx = c;
      return const SizedBox(key: ValueKey('probe1'));
    }), adsFree: true));
    await ready(t, find.byKey(const ValueKey('probe1')));
    final sub = listenPlacementAds(ctx, storiesAdsProvider, (ads) => seen.add(ads));
    expect(sub, isNotNull);
    ProviderScope.containerOf(ctx, listen: false).read(lateAds.notifier).deliver(const [_ad]);
    await pp(t, const Duration(milliseconds: 50));
    expect(seen.length, 1);
    expect(seen.single, isEmpty); /* ads-free viewer: gated empty list, never the ad */
    sub!.close();
  });

  testWidgets('story viewer: ads arriving after the first frame still produce a sponsored page', (t) async {
    await mockNetworkImagesFor(() async {
      await t.pumpWidget(app(StoryViewerScreen(initialGroup: 2, groups: [grp('A'), grp('B'), grp('C')])));
      await ready(t, find.byType(PageView));
      /* placement fetch still in flight: 3 story pages, no sponsored page, no ad anywhere */
      expect(find.text('Late Offer'), findsNothing);
      await t.fling(find.byType(PageView), const Offset(-600, 0), 2000);
      await pp(t, const Duration(milliseconds: 300));
      expect(find.text('Late Offer'), findsNothing); // still on group C: page 3 did not exist

      /* the fetch lands: the sponsored page appears at tray index 1 without reopening the viewer */
      final ctx = t.element(find.byType(PageView));
      ProviderScope.containerOf(ctx, listen: false).read(lateAds.notifier).deliver(const [_ad]);
      await pp(t, const Duration(milliseconds: 100));
      await t.fling(find.byType(PageView), const Offset(600, 0), 2000);
      await pp(t, const Duration(milliseconds: 300));
      expect(find.text('Late Offer'), findsOneWidget);
      expect(find.text('Acme'), findsOneWidget);
      await t.pumpWidget(app(const SizedBox()));
      await pp(t, const Duration(milliseconds: 100));
    });
  });
}
