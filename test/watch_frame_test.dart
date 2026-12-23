import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/common/themes.dart' show appTheme;
import 'package:alsrori_app/screens/feed/watch_screen.dart';
import 'package:alsrori_app/widgets/watch_card.dart';

import 'support/app_fonts.dart';
import 'support/material_font.dart';

/// The Watch screen as a phone draws it, from the site's own answer.
class _Disk extends AssetLoader {
  const _Disk();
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
    /* the post card's image cache asks for a directory; without a platform there is none */
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => Directory.systemTemp.path);
    await loadAppFonts();
    await loadIconFont();
    SharedPreferences.setMockInitialValues({'x-lang': 'ar'});
    await EasyLocalization.ensureInitialized();
  });

  testWidgets('the watch screen frame', (t) async {
    debugDisableShadows = false;
    watchRequest = (q) async => {
          'statusCode': 200,
          'body': {
            'status': 'success',
            'data': {
              'categories': [
                {'category_id': 1, 'category_name': 'عام'},
                {'category_id': 2, 'category_name': 'رياضة'},
                {'category_id': 3, 'category_name': 'تعليم'},
                {'category_id': 4, 'category_name': 'ترفيه'},
              ],
              'category': null,
              'posts': [
                {
                  'post_id': '901',
                  'post_type': 'video',
                  'text_plain': 'مراجعة سريعة لأهم أخبار اليوم في دقيقتين',
                  'post_author_name': 'محمود علي',
                  'post_author_verified': 1,
                  'privacy': 'public',
                  'reel': {
                    'thumbnail': 'https://alsrori.com/fx/watch-1.jpg',
                    'source_480p': 'https://alsrori.com/fx/watch-1.mp4',
                  },
                  'reactions': 12,
                  'comments': 3,
                  'shares': 1,
                  'views': 240,
                  'rating': 4.5,
                },
                {
                  'post_id': '902',
                  'post_type': 'video',
                  'text_plain': 'طريقة عمل القهوة المختصة في البيت',
                  'post_author_name': 'سارة',
                  'privacy': 'public',
                  'reel': {
                    'thumbnail': 'https://alsrori.com/fx/watch-2.jpg',
                    'source_480p': 'https://alsrori.com/fx/watch-2.mp4',
                  },
                  'reactions': 40,
                  'comments': 8,
                  'shares': 2,
                },
              ],
              'count': 2,
            },
            'has_more': true,
          }
        };
    /* the frame shows the real card, with a picture and a length, offline */
    final shot = File('assets/images/brand/alsrori_logo.png').readAsBytesSync();
    WatchCard.debugThumbBuilder = (url) => Image.memory(shot, fit: BoxFit.cover);
    WatchCard.durationReader = (url) async => '0:42';
    t.view.physicalSize = const Size(824, 1600);
    t.view.devicePixelRatio = 2.0;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
      child: EasyLocalization(
        supportedLocales: const [Locale('ar', 'SA')],
        path: 'assets/translations',
        assetLoader: const _Disk(),
        fallbackLocale: const Locale('ar', 'SA'),
        startLocale: const Locale('ar', 'SA'),
        child: Builder(builder: (context) {
          return MaterialApp(
            locale: context.locale,
            supportedLocales: context.supportedLocales,
            localizationsDelegates: context.localizationDelegates,
            theme: appTheme(isDark: false, context: context),
            debugShowCheckedModeBanner: false,
            home: const RepaintBoundary(key: ValueKey('frame'), child: WatchScreen()),
          );
        }),
      ),
    ));
    for (var i = 0; i < 50 && find.byKey(const ValueKey('watch_post-901')).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump(const Duration(milliseconds: 50));
    }
    await t.pump(const Duration(milliseconds: 150));
    /* the picture decodes off the test's own clock: let it land before the frame is taken */
    for (var i = 0; i < 6; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await t.pump(const Duration(milliseconds: 40));
    }
    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('/downloads/watch_screen.png').writeAsBytes(bytes!.buffer.asUint8List());
    });
    debugDisableShadows = true;
    expect(find.byKey(const ValueKey('watch_post-901')), findsOneWidget);
  });
}
