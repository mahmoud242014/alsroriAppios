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

/// Pressing «مهتم» and «سأتي إليها» on a real event, then reading the state back from the site.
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
  final eventId = Platform.environment['ALR_EVENT'] ?? '4';

  setUpAll(() async {
    await loadAppFonts();
    await loadIconFont();
    SharedPreferences.setMockInitialValues({'x-lang': 'ar'});
    await EasyLocalization.ensureInitialized();
    HttpOverrides.global = null;
  });

  testWidgets('press both controls on a live event', (t) async {
    if (cookie.isEmpty) {
      // ignore: avoid_print
      print('skipped: needs ALR_COOKIE');
      return;
    }
    eventsRequest = (q) async => Map<String, dynamic>.from(
        await sendAPIRequest('events/list', queryParameters: q, headers: {'Cookie': cookie}));
    eventConnectRequest = (action, id) async => Map<String, dynamic>.from(await sendAPIRequest(
        'user/connect',
        method: 'POST',
        body: {'do': action, 'id': int.tryParse(id) ?? id},
        headers: {'Cookie': cookie}));

    Future<void> state(String when) async {
      final r = await t.runAsync(() => sendAPIRequest('events/get',
          queryParameters: {'event_id': eventId}, headers: {'Cookie': cookie}));
      final b = r?['body'] is Map ? (r!['body'] as Map)['data'] : null;
      final e = b is Map ? b['event'] : null;
      // ignore: avoid_print
      print('STATE $when -> interested=${e is Map ? e['interested'] : '?'} '
          'is_interested=${e is Map ? e['is_interested'] : '?'} '
          'going=${e is Map ? e['going'] : '?'} is_going=${e is Map ? e['is_going'] : '?'}');
    }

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
                imageBuilder: (url) => Container(color: const Color(0xFF1D6FE0)),
              ),
            ),
          ),
        );
      }),
    ));

    Future<void> settleUntil(String key) async {
      for (var i = 0; i < 60 && find.byKey(Key(key)).evaluate().isEmpty; i++) {
        await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
        await t.pump(const Duration(milliseconds: 80));
      }
    }

    await settleUntil('event_$eventId');
    await state('before');
    expect(find.byKey(Key('event_$eventId')), findsOneWidget, reason: 'the live list has no row');

    await t.tap(find.byKey(Key('event_interest_$eventId')));
    for (var i = 0; i < 30; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await t.pump(const Duration(milliseconds: 80));
    }
    await state('after interest');

    /* the row leaves Discover once joined, so it is read from the interested view */
    await t.tap(find.byKey(const Key('events_tab_interested')));
    await settleUntil('event_$eventId');
    if (find.byKey(Key('event_go_$eventId')).evaluate().isNotEmpty) {
      await t.tap(find.byKey(Key('event_go_$eventId')));
      for (var i = 0; i < 30; i++) {
        await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
        await t.pump(const Duration(milliseconds: 80));
      }
    }
    await state('after going');

    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('/downloads/events_actions.png').writeAsBytes(bytes!.buffer.asUint8List());
    });
  });
}
