import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/screens/feed/events_screen.dart';

import 'support/app_fonts.dart';

/// The events card with both controls filled, drawn from a fixture row.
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

  testWidgets('the events card frame', (t) async {
    t.view.physicalSize = const Size(412 * 3, 892 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);

    eventsRequest = (q) async => {
          'statusCode': 200,
          'body': {
            'status': 'success',
            'data': {
              'events': [
                {
                  'event_id': 4,
                  'title': 'أمسية شعرية في وسط البلد',
                  'cover': 'https://example.invalid/e.jpg',
                  'start_date': '2026-12-22 19:00:00',
                  'end_date': '2026-12-22 21:00:00',
                  'place': 'وسط البلد، القاهرة',
                  'is_online': false,
                  'privacy': 'public',
                  'category_id': 13,
                  'category_name': 'الأدب',
                  'going': 1,
                  'interested': 1,
                  'is_going': true,
                  'is_interested': true,
                }
              ],
              'paging': {'page': 1, 'results': 1, 'has_more': false},
              'filters': {
                'types': [
                  {'key': 'all', 'label': 'جميع الأنواع'},
                  {'key': 'in_person', 'label': 'حضورياً'},
                  {'key': 'online', 'label': 'مناسبة عبر الإنترنت'},
                ],
                'categories': [
                  {'category_id': 13, 'parent_id': 0, 'name': 'الأدب'},
                ],
              },
              'words': {'empty': 'لا توجد بيانات للعرض'},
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
              /* the screen asks the identity provider whose rows it shows, as it does in the app */
              child: ProviderScope(child: EventsScreen(
                openEvent: (_, __) {},
                imageBuilder: (url) => Image.memory(
                    File('/downloads/event_cover.jpg').readAsBytesSync(),
                    fit: BoxFit.cover),
              )),
            ),
          ),
        );
      }),
    ));
    for (var i = 0; i < 40 && find.byKey(const Key('event_4')).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 30)));
      await t.pump(const Duration(milliseconds: 60));
    }
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
    await t.pump(const Duration(milliseconds: 100));

    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('/downloads/events_row.png').writeAsBytes(bytes!.buffer.asUint8List());
    });
  });
}
