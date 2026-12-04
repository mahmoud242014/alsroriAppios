import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:network_image_mock/network_image_mock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:alsrori_app/screens/feed/space_screen.dart';

class _Disk extends AssetLoader {
  const _Disk();
  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async => Map<String, dynamic>.from(
      jsonDecode(await File('$path/${locale.languageCode}-${locale.countryCode}.json').readAsString()) as Map);
}

Map<String, dynamic> ok(Map d) => {'statusCode': 200, 'body': {'status': 'success', 'data': d}};

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized();
    await EasyLocalization.ensureInitialized();
  });
  tearDown(() => debugSpaceLoader = null);

  Future<void> open(WidgetTester t, Map<String, dynamic> info) async {
    debugSpaceLoader = (type, id) async => ok({'info': info, 'locked': false, 'posts': const []});
    t.view.physicalSize = const Size(1080, 2200);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await mockNetworkImagesFor(() async {
      await t.pumpWidget(ProviderScope(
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
                  home: const SpaceScreen(type: 'event', id: '9'))),
        ),
      ));
      for (var i = 0; i < 40 && find.text('Concert').evaluate().isEmpty; i++) {
        await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
        await t.pump(const Duration(milliseconds: 100));
      }
    });
  }

  Map<String, dynamic> info({Object? pageEvent, String? tickets, String? prices}) => {
        'id': 9,
        'title': 'Concert',
        'description': '',
        'picture': '',
        'cover': null,
        'count': 10,
        'privacy': 'public',
        'i_am_in': 'off',
        'start': '2026-12-12 18:00:00',
        'location': 'Cairo',
        'interested': 2,
        if (pageEvent != null) 'is_page_event': pageEvent,
        if (tickets != null) 'tickets_link': tickets,
        if (prices != null) 'prices': prices,
      };

  testWidgets('page event shows prices and tickets link (read-only); plain event shows neither', (t) async {
    await open(t, info(pageEvent: 1, tickets: 'https://tickets.example.com/concert', prices: 'VIP 300 / Regular 150'));
    expect(find.byKey(const Key('space_event_prices')), findsOneWidget);
    expect(find.byKey(const Key('space_event_tickets')), findsOneWidget);
    expect(find.textContaining('VIP 300'), findsOneWidget);
    expect(find.textContaining('https://tickets.example.com/concert'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));

    /* not a page event: nothing shows even when the fields arrive */
    await open(t, info(tickets: 'https://tickets.example.com/x', prices: '100'));
    expect(find.byKey(const Key('space_event_prices')), findsNothing);
    expect(find.byKey(const Key('space_event_tickets')), findsNothing);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));

    /* page event with no facts: no empty rows */
    await open(t, info(pageEvent: true));
    expect(find.byKey(const Key('space_event_prices')), findsNothing);
    expect(find.byKey(const Key('space_event_tickets')), findsNothing);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });
}
