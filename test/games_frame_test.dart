import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/screens/feed/games_screen.dart';

import 'support/app_fonts.dart';

/// The games section as a phone shows it, with the site's own Pool game and its own words.
class _Disk extends AssetLoader {
  const _Disk();
  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async =>
      Map<String, dynamic>.from(jsonDecode(
          await File('$path/${locale.languageCode}-${locale.countryCode}.json')
              .readAsString()) as Map);
}

void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIconFont();
    SharedPreferences.setMockInitialValues({'x-lang': 'ar'});
    await EasyLocalization.ensureInitialized();
  });

  testWidgets('the games section frame', (t) async {
    t.view.physicalSize = const Size(412 * 3, 892 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);

    gamesRequest = (q) async => {
          'statusCode': 200,
          'body': {
            'status': 'success',
            'data': {
              'games': [
                {
                  'game_id': 1,
                  'title': 'Pool',
                  'thumbnail': 'https://example.invalid/pool.webp',
                  'thumbnail_thumb': 'https://example.invalid/pool.webp',
                  'genres_list': [
                    {'genre_id': 1, 'genre_name': 'بلياردو'}
                  ],
                }
              ],
              /* the site's own genre names, Arabic as it now returns them */
              'genres': [
                for (final (i, n) in const [
                  (1, 'بلياردو'),
                  (2, 'مغامرات'),
                  (3, 'رسوم متحركة'),
                  (4, 'كوميديا'),
                  (5, 'جريمة'),
                  (6, 'وثائقي'),
                ])
                  {'genre_id': i, 'genre_name': n},
              ],
              'has_more': false,
            }
          }
        };

    await t.pumpWidget(EasyLocalization(
      supportedLocales: const [Locale('ar', 'SA')],
      path: 'assets/translations',
      assetLoader: const _Disk(),
      fallbackLocale: const Locale('ar', 'SA'),
      startLocale: const Locale('ar', 'SA'),
      child: Builder(builder: (context) {
        return RepaintBoundary(
          key: const ValueKey('frame'),
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: ThemeData.light(),
            locale: context.locale,
            localizationsDelegates: context.localizationDelegates,
            supportedLocales: context.supportedLocales,
            home: Directionality(
              textDirection: ui.TextDirection.rtl,
              child: GamesScreen(
                openGame: (_, __) {},
                /* the site's own artwork, decoded from the bytes: a webp through Image.file
                   renders blank in the test codec */
                imageBuilder: (url) => Image.memory(
                    File('/downloads/game_pool.webp').readAsBytesSync(),
                    fit: BoxFit.cover),
              ),
            ),
          ),
        );
      }),
    ));
    for (var i = 0; i < 40 && find.byKey(const Key('game_1')).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 30)));
      await t.pump(const Duration(milliseconds: 60));
    }
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await t.pump(const Duration(milliseconds: 200));

    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('/downloads/games_section.png').writeAsBytes(bytes!.buffer.asUint8List());
    });
  });
}
