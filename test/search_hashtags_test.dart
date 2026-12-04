import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:alsrori_app/screens/feed/site_search_screen.dart';

class _Disk extends AssetLoader {
  const _Disk();
  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async => Map<String, dynamic>.from(
      jsonDecode(await File('$path/${locale.languageCode}-${locale.countryCode}.json').readAsString()) as Map);
}

Map<String, dynamic> ok(List data) => {'statusCode': 200, 'body': {'status': 'success', 'data': data}};
Map<String, dynamic> err(int code) => {'statusCode': code, 'body': {'status': 'error', 'message': 'x'}};

void main() {
  late List<List<Object?>> calls;
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized();
    await EasyLocalization.ensureInitialized();
  });
  setUp(() {
    calls = [];
    siteSearchDebounce = const Duration(milliseconds: 50);
    siteSearchTimeout = const Duration(seconds: 15);
    siteSearchRequest = (q, tab, offset) async {
      calls.add(['search', q, tab, offset]);
      return ok([]);
    };
    trendingHashtagsRequest = () async {
      calls.add(['trending']);
      return ok([
        {'hashtag': 'alsrori', 'frequency': '12'},
        {'hashtag': '#cairo', 'frequency': '4'},
      ]);
    };
  });

  Future<void> open(WidgetTester t) async {
    t.view.physicalSize = const Size(2700, 1700);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(EasyLocalization(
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
              home: const SiteSearchScreen())),
    ));
    for (var i = 0; i < 40 && find.byKey(const Key('site_search_input')).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> toHashtags(WidgetTester t) async {
    await t.tap(find.text('Hashtags'));
    for (var i = 0; i < 40 && find.byKey(const Key('trending_list')).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> done(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  }

  testWidgets('hashtags tab shows trending on empty query; tapping a tag searches posts for #tag', (t) async {
    await open(t);
    await toHashtags(t);
    expect(find.byKey(const Key('trending_header')), findsOneWidget);
    expect(find.byKey(const Key('trending_item_alsrori')), findsOneWidget);
    expect(calls.where((c) => c[0] == 'trending'), hasLength(1));
    expect(calls.where((c) => c[0] == 'search'), isEmpty);

    calls.clear();
    await t.tap(find.byKey(const Key('trending_item_alsrori')));
    await t.pump(const Duration(milliseconds: 300));
    await t.pump(const Duration(milliseconds: 200));
    /* the tap moved to the posts tab and searched the #tag */
    final searches = calls.where((c) => c[0] == 'search').toList();
    expect(searches, isNotEmpty);
    expect(searches.last[1], '#alsrori');
    expect(searches.last[2], 'posts');
    final input = t.widget<TextField>(find.byKey(const Key('site_search_input')));
    expect(input.controller!.text, '#alsrori');
    await done(t);
  });

  testWidgets('typing a term on the hashtags tab searches tab=hashtags', (t) async {
    await open(t);
    await toHashtags(t);
    calls.clear();
    await t.enterText(find.byKey(const Key('site_search_input')), 'sport');
    await t.pump(const Duration(milliseconds: 300));
    await t.pump(const Duration(milliseconds: 200));
    final searches = calls.where((c) => c[0] == 'search').toList();
    expect(searches, isNotEmpty);
    expect(searches.last[1], 'sport');
    expect(searches.last[2], 'hashtags');
    await done(t);
  });

  testWidgets('trending 404 hides the section without an error; other failures offer retry', (t) async {
    trendingHashtagsRequest = () async {
      calls.add(['trending']);
      return err(404);
    };
    await open(t);
    await t.tap(find.text('Hashtags'));
    for (var i = 0; i < 20; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.byKey(const Key('trending_list')), findsNothing);
    expect(find.byKey(const Key('trending_error')), findsNothing);
    expect(find.byKey(const Key('search_hint_hashtags')), findsOneWidget);

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));

    calls.clear();
    var served = false;
    trendingHashtagsRequest = () async {
      calls.add(['trending']);
      if (!served) return err(500);
      return ok([
        {'hashtag': 'back', 'frequency': '2'},
      ]);
    };
    await open(t);
    await t.tap(find.text('Hashtags'));
    for (var i = 0; i < 30 && find.byKey(const Key('trending_error')).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.byKey(const Key('trending_error')), findsOneWidget);
    served = true;
    await t.tap(find.byKey(const Key('trending_retry')));
    for (var i = 0; i < 30 && find.byKey(const Key('trending_item_back')).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.byKey(const Key('trending_item_back')), findsOneWidget);
    await done(t);
  });
}
