import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/screens/feed/games_screen.dart';

/// The games section against the site's own answer shape: the catalogue, the played list, the
/// server's genre row, and the site's words.
class _Disk extends AssetLoader {
  const _Disk();
  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async =>
      Map<String, dynamic>.from(jsonDecode(
          await File('$path/${locale.languageCode}-${locale.countryCode}.json')
              .readAsString()) as Map);
}

Map<String, dynamic> ok(Map<String, dynamic> data) => {
      'statusCode': 200,
      'body': {'status': 'success', 'data': data}
    };

void main() {
  late List<Map<String, String>> calls;
  late Map<String, dynamic> Function() next;
  late List<GameItem> opened;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({'x-lang': 'ar'});
    TestWidgetsFlutterBinding.ensureInitialized();
    await EasyLocalization.ensureInitialized();
  });

  setUp(() {
    calls = [];
    opened = [];
    next = () => ok({
          'games': [
            {
              'game_id': 1,
              'title': 'Pool',
              'thumbnail': 'https://example.invalid/pool.webp',
              'thumbnail_thumb': 'https://example.invalid/pool.webp',
              'genres_list': [
                {'genre_id': 1, 'genre_name': 'Pool'}
              ],
            }
          ],
          'genres': [
            {'genre_id': 1, 'genre_name': 'Pool'},
            {'genre_id': 2, 'genre_name': 'Adventure'},
          ],
          'has_more': false,
        });
    gamesRequest = (q) async {
      calls.add(Map<String, String>.from(q));
      return next();
    };
  });

  Future<void> pump(WidgetTester t) async {
    t.view.physicalSize = const Size(412 * 3, 892 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(EasyLocalization(
      supportedLocales: const [Locale('ar', 'SA'), Locale('en', 'US')],
      path: 'assets/translations',
      assetLoader: const _Disk(),
      startLocale: const Locale('ar', 'SA'),
      child: Builder(builder: (context) {
        return MaterialApp(
          locale: context.locale,
          localizationsDelegates: context.localizationDelegates,
          supportedLocales: context.supportedLocales,
          home: GamesScreen(openGame: (_, g) => opened.add(g)),
        );
      }),
    ));
    for (var i = 0; i < 40 && find.byKey(const Key('game_1')).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 30)));
      await t.pump(const Duration(milliseconds: 60));
    }
  }

  testWidgets('the catalogue is the site\'s own list, with its genres and its words', (t) async {
    await pump(t);

    expect(calls.single['offset'], '0');
    expect(calls.single.containsKey('played'), isFalse);
    expect(find.byKey(const Key('game_1')), findsOneWidget);
    expect(find.text('Pool'), findsWidgets);
    /* the site's own word on the card */
    expect(find.text('تشغيل'), findsOneWidget);
    /* the server's genre row, not a client copy */
    expect(find.byKey(const Key('games_genre_all')), findsOneWidget);
    expect(find.byKey(const Key('games_genre_2')), findsOneWidget);
    /* the site's page title and its two tabs */
    expect(find.text('الألعاب'), findsWidgets);
    expect(find.byKey(const Key('games_tab_mine')), findsOneWidget);
    expect(find.text('العابك'), findsOneWidget);
  });

  testWidgets('your games asks the site with played=1', (t) async {
    await pump(t);
    await t.tap(find.byKey(const Key('games_tab_mine')));
    await t.pumpAndSettle();
    expect(calls.last['played'], '1');
  });

  testWidgets('a genre chip filters by the server\'s id', (t) async {
    await pump(t);
    await t.tap(find.byKey(const Key('games_genre_2')));
    await t.pumpAndSettle();
    expect(calls.last['genre_id'], '2');
  });

  testWidgets('a game opens, and the site\'s own page is what opens', (t) async {
    await pump(t);
    await t.tap(find.byKey(const Key('game_1')));
    await t.pumpAndSettle();
    expect(opened.single.id, '1');
    expect(GamePlayScreen.urlFor(opened.single), 'https://alsrori.com/games/1/Pool');
  });

  testWidgets('an empty answer shows the site\'s own empty line', (t) async {
    next = () => ok({'games': const [], 'genres': const [], 'has_more': false});
    await pump(t);
    expect(find.text('لا توجد بيانات للعرض'), findsOneWidget);
  });
}
