@Tags(['live'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/screens/feed/events_screen.dart';
import 'package:alsrori_app/utilities/functions.dart' show sendAPIRequest;

import 'support/app_fonts.dart';

/// The events section against the real site as 194: the real listing, the real row, the real cover.
class _Disk extends AssetLoader {
  const _Disk();
  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async =>
      Map<String, dynamic>.from(jsonDecode(
          await File('$path/${locale.languageCode}-${locale.countryCode}.json')
              .readAsString()) as Map);
}

void main() {
  final cookie = Platform.environment['ALR_COOKIE'] ?? '';

  setUpAll(() async {
    await loadAppFonts();
    await loadIconFont();
    SharedPreferences.setMockInitialValues({'x-lang': 'ar'});
    await EasyLocalization.ensureInitialized();
    HttpOverrides.global = null;
  });

  testWidgets('the live event row', (t) async {
    if (cookie.isEmpty) {
      // ignore: avoid_print
      print('skipped: needs ALR_COOKIE');
      return;
    }
    eventsRequest = (q) async => Map<String, dynamic>.from(
        await sendAPIRequest('events/list',
            queryParameters: q, headers: {'Cookie': cookie}));
    t.view.physicalSize = const Size(412 * 3, 892 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);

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
              child: EventsScreen(
                openEvent: (_, __) {},
                imageBuilder: (url) => Image.memory(
                    File('/downloads/event_cover.jpg').readAsBytesSync(),
                    fit: BoxFit.cover),
              ),
            ),
          ),
        );
      }),
    ));

    for (var i = 0; i < 60 && find.byKey(const Key('event_2')).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await t.pump(const Duration(milliseconds: 80));
    }
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await t.pump(const Duration(milliseconds: 100));

    expect(find.byKey(const Key('event_2')), findsOneWidget,
        reason: 'the live list did not return event 2');
    expect(find.text('ليلة موسيقية في دار الأوبرا'), findsOneWidget);

    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('/downloads/events_section.png').writeAsBytes(bytes!.buffer.asUint8List());
    });
  });
}
