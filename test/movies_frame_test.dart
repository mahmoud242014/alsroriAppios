import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/screens/feed/movies_screen.dart';

import 'support/app_fonts.dart';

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

  testWidgets('the movies page frame', (t) async {
    t.view.physicalSize = const Size(412 * 3, 892 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);

    moviesRequest = (q) async => {
          'statusCode': 200,
          'body': {
            'status': 'success',
            'data': {
              'movies': [
                {
                  'movie_id': 1,
                  'title': 'فيلم تجريبي',
                  'cover': 'https://example.invalid/m.jpg',
                  'genres': [
                    {'genre_id': 1, 'name': 'أكشن'},
                    {'genre_id': 4, 'name': 'كوميديا'},
                  ],
                }
              ],
              'genres': [
                {'genre_id': 1, 'name': 'أكشن'},
                {'genre_id': 2, 'name': 'مغامرات'},
                {'genre_id': 4, 'name': 'كوميديا'},
              ],
              'paging': {'page': 1, 'results': 1, 'has_more': false},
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
              child: MoviesScreen(
                openMovie: (_, __) {},
                imageBuilder: (url) => Container(color: const Color(0xFF203040)),
              ),
            ),
          ),
        );
      }),
    ));
    for (var i = 0; i < 40 && find.byKey(const Key('movie_1')).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 30)));
      await t.pump(const Duration(milliseconds: 60));
    }
    expect(find.byKey(const Key('movies_grid')), findsOneWidget);

    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('/downloads/movies_screen.png').writeAsBytes(bytes!.buffer.asUint8List());
    });
  });
}
