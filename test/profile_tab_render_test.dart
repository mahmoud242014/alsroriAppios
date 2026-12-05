import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:alsrori_app/providers/feed_provider.dart';
import 'package:alsrori_app/screens/feed/profile_tab_screen.dart';
import 'package:alsrori_app/screens/feed/profile_screen.dart';
import 'support/highlights_stub.dart';

/// easy_localization's RootBundleAssetLoader only completes for the first
/// EasyLocalization instance in a test process; later instances never render.
/// Same JSON read from disk (see points_render_test.dart).
class _DiskAssetLoader extends AssetLoader {
  const _DiskAssetLoader();

  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async {
    final code = (locale.countryCode == null || locale.countryCode!.isEmpty)
        ? locale.languageCode
        : '${locale.languageCode}-${locale.countryCode}';
    final raw = await File('$path/$code.json').readAsString();
    return Map<String, dynamic>.from(jsonDecode(raw) as Map);
  }
}

void main() {
  setUpAll(() async {
    stubHighlights();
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

  const scenes = ['profile', 'grid', 'subscribers', 'videos'];
  for (final scene in scenes) {
    for (final dark in [true, false]) {
      testWidgets('scene $scene, ${dark ? 'dark' : 'light'}', (t) async {
        t.view.physicalSize = const Size(960, 2000);
        t.view.devicePixelRatio = 3;
        addTearDown(t.view.reset);
        profileTabFetcher = (q) async => scene == 'subscribers'
            ? {'statusCode': 200, 'body': {'data': [], 'has_more': false, 'needs_subscription': true}}
            : {
                'statusCode': 200,
                'body': {
                  'has_more': false,
                  'needs_subscription': false,
                  'data': [
                    for (var i = 1; i <= 7; i++) {'video_id': i, 'post_id': i, 'thumbnail': '', 'album_id': i, 'photo_id': i, 'title': i == 2 ? 'رحلة الصيف الطويلة جدا' : 'ألبوم $i', 'cover': '', 'source': ''}
                  ],
                }
              };
        final Widget home = scene == 'profile'
            ? const ProfileScreen(username: 'omar.k')
            : ProfileTabScreen(username: 'omar.k', view: scene == 'grid' ? 'albums' : scene == 'videos' ? 'videos' : 'photos');
        await t.pumpWidget(ProviderScope(
          overrides: [
            profileProvider.overrideWith((ref, u) async => {
                  'profile': {
                    'user_id': 9, 'user_name': 'omar.k', 'user_fullname': 'عمر خالد', 'user_picture': '', 'user_cover': '',
                    'user_verified': true, 'user_biography': 'مصمم ومحب للتصوير', 'friends_count': 12, 'friendship': 'add', 'following': 'follow', 'is_me': false
                  },
                  'posts': [],
                  'has_more': false,
                })
          ],
          child: EasyLocalization(
            supportedLocales: const [Locale('ar', 'SA')],
            path: 'assets/translations',
            assetLoader: const _DiskAssetLoader(),
            fallbackLocale: const Locale('ar', 'SA'),
            startLocale: const Locale('ar', 'SA'),
            child: Builder(
                builder: (context) => MaterialApp(
                      locale: context.locale,
                      supportedLocales: context.supportedLocales,
                      localizationsDelegates: context.localizationDelegates,
                      theme: ThemeData(fontFamily: 'Tajawal', useMaterial3: true, colorSchemeSeed: Colors.indigo),
                      darkTheme: ThemeData(brightness: Brightness.dark, fontFamily: 'Tajawal', useMaterial3: true, colorSchemeSeed: Colors.indigo),
                      themeMode: dark ? ThemeMode.dark : ThemeMode.light,
                      debugShowCheckedModeBanner: false,
                      home: home,
                    )),
          ),
        ));
        for (var k = 0; k < 100 && find.byType(Scaffold).evaluate().isEmpty; k++) {
          await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
          await t.pump(const Duration(milliseconds: 50));
        }
        for (var k = 0; k < 2; k++) {
          await t.runAsync(() => Future.delayed(const Duration(milliseconds: 200)));
          for (var i = 0; i < 5; i++) {
            await t.pump(const Duration(milliseconds: 100));
          }
        }
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/profile_${scene}_ar_320_${dark ? 'dark' : 'light'}.png'));
      });
    }
  }
}
