import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:alsrori_app/providers/feed_provider.dart';
import 'package:alsrori_app/providers/user_provider.dart';
import 'package:alsrori_app/screens/feed/videos_screen.dart';
import 'package:alsrori_app/widgets/ad_card.dart';

class _Disk extends AssetLoader {
  const _Disk();
  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async => Map<String, dynamic>.from(
      jsonDecode(await File('$path/${locale.languageCode}-${locale.countryCode}.json').readAsString()) as Map);
}

class _U extends UserNotifier {
  final bool free;
  _U(this.free);
  @override
  Map<String, dynamic> build() => {'user_id': '1', 'user_fullname': 'Me', if (free) 'ads_free': true};
}

const _ad = {'id': 'a1', 'advertiser_name': 'Shop', 'title': 'Fixture ad', 'text': 'offline fixture', 'image': '', 'cta': 'Open'};

Map<String, dynamic> _post(int i) => {'post_id': '$i', 'post_author_name': 'Ali', 'views': 1, 'text_plain': 'video $i'};

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized();
    await EasyLocalization.ensureInitialized();
  });
  late List<String> asked;
  Future<void> finish(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 300)));
    await t.pump(const Duration(seconds: 12));
    t.takeException();
  }

  setUp(() {
    asked = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync().path,
    );
    videosListSend = (path, {queryParameters}) async {
      asked.add('$path ${queryParameters?['filter']}');
      return {
        'statusCode': 200,
        'body': {'data': [for (var i = 1; i <= 6; i++) _post(i)], 'has_more': false}
      };
    };
  });

  Future<void> show(WidgetTester t, {required List<Map> ads, bool free = false}) async {
    t.view.physicalSize = const Size(900, 6000);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
      overrides: [feedAdsProvider.overrideWithValue(ads), userProvider.overrideWith(() => _U(free))],
      child: EasyLocalization(
        supportedLocales: const [Locale('en', 'US')],
        path: 'assets/translations',
        assetLoader: const _Disk(),
        fallbackLocale: const Locale('en', 'US'),
        startLocale: const Locale('en', 'US'),
        child: Builder(
            builder: (c) => MaterialApp(
                locale: c.locale,
                supportedLocales: c.supportedLocales,
                localizationsDelegates: c.localizationDelegates,
                home: const VideosScreen())),
      ),
    ));
    for (var i = 0; i < 8; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 200)));
      await t.pump(const Duration(milliseconds: 300));
      t.takeException(); /* avatar image requests (no network in tests) */
    }
  }

  testWidgets('no ads from the placement: the list shows only videos', (t) async {
    await show(t, ads: const []);
    expect(find.text('video 1'), findsOneWidget);
    expect(find.byType(AdCard), findsNothing);
    expect(asked, ['feed/posts video']);
    await finish(t);
  });

  testWidgets('with an ad from the newsfeed placement: a sponsored card after every 3rd video, all 6 videos kept', (t) async {
    await show(t, ads: const [_ad]);
    /* the site's feed cadence: one campaign card after the 3rd and 6th post */
    expect(find.byType(AdCard), findsNWidgets(2));
    for (var i = 1; i <= 6; i++) {
      expect(find.text('video $i'), findsOneWidget);
    }
    final firstAdY = t.getTopLeft(find.byType(AdCard).first).dy;
    expect(firstAdY, greaterThan(t.getTopLeft(find.text('video 3')).dy));
    expect(firstAdY, lessThan(t.getTopLeft(find.text('video 4')).dy));
    await finish(t);
  });

  testWidgets('an ads-free user sees no ad even when the placement returns one', (t) async {
    await show(t, ads: const [_ad], free: true);
    expect(find.byType(AdCard), findsNothing);
    expect(find.text('video 6'), findsOneWidget);
    await finish(t);
  });
}
