import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/screens/feed/events_screen.dart';

/// The events section against the site's own answer: its words, its filters, its row fields.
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

Map<String, dynamic> fixture({bool empty = false}) => {
      'view': 'discover',
      'type': 'all',
      'country': 0,
      'category_id': 0,
      'events': empty
          ? const []
          : [
              {
                'event_id': 1,
                'title': 'مناسبة اختبار التطبيق',
                'cover': 'https://example.invalid/e.webp',
                'start_date': '2026-12-21 15:26:51',
                'end_date': '2026-12-22 15:26:51',
                'place': 'القاهرة',
                'is_online': false,
                'privacy': 'public',
                'category_id': 1,
                'category_name': 'الفنون',
                'going': 3,
                'interested': 7,
                'is_going': false,
                'is_interested': false,
                'is_invited': false,
                'url': 'https://alsrori.com/events/1',
              }
            ],
      'paging': {'page': 1, 'results': empty ? 0 : 1, 'has_more': false},
      'filters': {
        'types': [
          {'key': 'all', 'label': 'جميع الأنواع'},
          {'key': 'in_person', 'label': 'حضورياً'},
          {'key': 'online', 'label': 'مناسبة عبر الإنترنت'},
        ],
        'categories': [
          {'category_id': 1, 'parent_id': 0, 'name': 'الفنون'},
          {'category_id': 2, 'parent_id': 0, 'name': 'القضايا'},
        ],
      },
      'words': {'empty': 'لا توجد بيانات للعرض', 'more': 'شاهد المزيد'},
    };

void main() {
  late List<Map<String, String>> calls;
  late Map<String, dynamic> Function() next;
  late List<EventRow> opened;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({'x-lang': 'ar'});
    TestWidgetsFlutterBinding.ensureInitialized();
    await EasyLocalization.ensureInitialized();
  });

  setUp(() {
    calls = [];
    opened = [];
    next = () => ok(fixture());
    eventsRequest = (q) async {
      calls.add(Map<String, String>.from(q));
      return next();
    };
  });

  Future<void> pump(WidgetTester t) async {
    t.view.physicalSize = const Size(412 * 3, 892 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(EasyLocalization(
      supportedLocales: const [Locale('ar', 'SA')],
      path: 'assets/translations',
      assetLoader: const _Disk(),
      fallbackLocale: const Locale('ar', 'SA'),
      startLocale: const Locale('ar', 'SA'),
      child: Builder(builder: (context) => MaterialApp(
            locale: context.locale,
            localizationsDelegates: context.localizationDelegates,
            supportedLocales: context.supportedLocales,
            home: EventsScreen(openEvent: (_, e) => opened.add(e)),
          )),
    ));
    for (var i = 0; i < 40 && find.byKey(const Key('event_1')).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 25)));
      await t.pump(const Duration(milliseconds: 50));
    }
  }

  testWidgets('the row is drawn from the site\'s own fields and words', (t) async {
    await pump(t);
    expect(calls.single['view'], 'discover');
    expect(find.text('مناسبة اختبار التطبيق'), findsOneWidget);
    expect(find.text('القاهرة'), findsOneWidget);
    expect(find.text('2026-12-21 15:26:51'), findsOneWidget);
    expect(find.text('الفنون'), findsWidgets);
    /* the counts carry the site's own tab words */
    expect(find.text('3 سأتي إليها'), findsOneWidget);
    expect(find.text('7 مهتم'), findsOneWidget);
    /* the type filter is the server's, not ours */
    expect(find.text('جميع الأنواع'), findsOneWidget);
    expect(find.text('حضورياً'), findsOneWidget);
    expect(find.text('مناسبة عبر الإنترنت'), findsOneWidget);
  });

  testWidgets('a view tab asks the site for that view', (t) async {
    await pump(t);
    await t.tap(find.byKey(const Key('events_tab_going')));
    await t.pumpAndSettle();
    expect(calls.last['view'], 'going');
  });

  testWidgets('a category chip sends its id', (t) async {
    await pump(t);
    await t.tap(find.byKey(const Key('events_category_2')));
    await t.pumpAndSettle();
    expect(calls.last['category_id'], '2');
  });

  testWidgets('an empty answer shows the site\'s own sentence', (t) async {
    next = () => ok(fixture(empty: true));
    await pump(t);
    expect(find.text('لا توجد بيانات للعرض'), findsOneWidget);
  });

  testWidgets('an event opens the app\'s event page', (t) async {
    await pump(t);
    await t.tap(find.byKey(const Key('event_1')));
    await t.pumpAndSettle();
    expect(opened.single.id, '1');
  });
}
