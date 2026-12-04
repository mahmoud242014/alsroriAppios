import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:alsrori_app/screens/feed/market_browse_screen.dart';

class _Disk extends AssetLoader {
  const _Disk();
  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async => Map<String, dynamic>.from(
      jsonDecode(await File('$path/${locale.languageCode}-${locale.countryCode}.json').readAsString()) as Map);
}

Map<String, dynamic> ok(List data, {bool more = false}) => {'statusCode': 200, 'body': {'status': 'success', 'data': data, 'has_more': more}};
Map<String, dynamic> err(int code) => {'statusCode': code, 'body': {'status': 'error', 'message': 'x'}};

Map product(String id, String name, {String price = '', String location = ''}) =>
    {'post_id': id, 'product': {'name': name, 'price_formatted': price, 'location': location, 'text': ''}, 'photos': const []};

void main() {
  late List<Map<String, String>> calls;
  late Map<String, dynamic> Function() next;
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized();
    await EasyLocalization.ensureInitialized();
  });
  setUp(() {
    calls = [];
    marketDebounce = const Duration(milliseconds: 50);
    marketTimeout = const Duration(seconds: 15);
    next = () => ok([product('7', 'Bike', price: 'EGP 900')], more: true);
    marketRequest = (params) async {
      calls.add(Map<String, String>.from(params));
      return next();
    };
    marketCategoriesRequest = () async => ok([
          {'category_id': 3, 'category_name': 'Vehicles', 'parent_id': 0, 'sub_categories': [
            {'category_id': 31, 'category_name': 'Bikes', 'parent_id': 3},
          ]},
          {'category_id': 4, 'category_name': 'Phones', 'parent_id': 0, 'sub_categories': const []},
        ]);
  });

  Future<void> open(WidgetTester t) async {
    t.view.physicalSize = const Size(2700, 2000);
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
              home: const MarketBrowseScreen())),
    ));
    for (var i = 0; i < 40 && find.byKey(const Key('market_list')).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> done(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  }

  testWidgets('rows render with price; Load more sends the next page index and stops at has_more=false', (t) async {
    await open(t);
    expect(find.byKey(const Key('market_item_7')), findsOneWidget);
    expect(find.text('Bike'), findsOneWidget);
    expect(find.text('EGP 900'), findsOneWidget);
    expect(calls.single.containsKey('offset'), isFalse); /* first page sends no offset */

    next = () => ok([product('8', 'Phone')], more: false);
    await t.tap(find.byKey(const Key('market_more')));
    for (var i = 0; i < 30 && find.byKey(const Key('market_item_8')).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(calls.last['offset'], '1');
    expect(find.byKey(const Key('market_item_8')), findsOneWidget);
    expect(find.byKey(const Key('market_more')), findsNothing);
    await done(t);
  });

  testWidgets('search text, sort, category+subcategory, location and distance reach the request', (t) async {
    await open(t);
    calls.clear();
    await t.enterText(find.byKey(const Key('market_search')), 'bike');
    await t.pump(const Duration(milliseconds: 150));
    await t.pump(const Duration(milliseconds: 100));
    expect(calls.last['q'], 'bike');

    await t.tap(find.byKey(const Key('market_sort')));
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.text('Price: low to high').last);
    await t.pump(const Duration(milliseconds: 300));
    expect(calls.last['sort'], 'price-low');

    await t.tap(find.byKey(const Key('market_filters_toggle')));
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.byKey(const Key('market_category')));
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.text('Vehicles').last);
    await t.pump(const Duration(milliseconds: 300));
    expect(calls.last['category_id'], '3');
    await t.tap(find.byKey(const Key('market_subcategory')));
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.text('Bikes').last);
    await t.pump(const Duration(milliseconds: 300));
    expect(calls.last['category_id'], '31'); /* the sub id wins */

    await t.enterText(find.byKey(const Key('market_location')), 'Cairo');
    await t.enterText(find.byKey(const Key('market_distance')), '25');
    await t.pump(const Duration(milliseconds: 150));
    await t.pump(const Duration(milliseconds: 100));
    expect(calls.last['location'], 'Cairo');
    expect(calls.last['distance'], '25');
    await done(t);
  });

  testWidgets('feed/market 404 says unavailable; categories 404 hides only the category filter; other failures retry', (t) async {
    next = () => err(404);
    await open(t);
    expect(find.byKey(const Key('market_off')), findsOneWidget);
    expect(find.byKey(const Key('market_list')), findsNothing);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));

    var catServed = false;
    marketCategoriesRequest = () async {
      if (!catServed) return err(404);
      return ok(const []);
    };
    next = () {
      return calls.where((c) => true).length < 2 ? err(500) : ok([product('9', 'Chair')]);
    };
    calls.clear();
    await open(t);
    for (var i = 0; i < 30 && find.byKey(const Key('market_error')).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.byKey(const Key('market_error')), findsOneWidget);
    await t.tap(find.byKey(const Key('market_filters_toggle')));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('market_category')), findsNothing); /* 404 hid the category filter */
    await t.tap(find.byKey(const Key('market_retry')));
    for (var i = 0; i < 30 && find.byKey(const Key('market_item_9')).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.byKey(const Key('market_item_9')), findsOneWidget);
    await done(t);
  });
}
