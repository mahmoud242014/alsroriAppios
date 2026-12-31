import 'dart:io';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/screens/feed/ai_compose_sheet.dart';
import 'package:alsrori_app/utilities/ai_api.dart';

import 'support/app_fonts.dart';

/// A balance too small to write with: the button must not be pressable, and the way to get credit
/// must be visible rather than implied.
void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
    await loadAppFonts();
    await loadIconFont();
  });

  testWidgets('no credit disables the write and offers the buy, which is itself not live yet', (t) async {
    var asked = false;
    aiRequest = (endpoint, {body}) async {
      if (endpoint == 'feed/ai/options') {
        return {
          'statusCode': 200,
          'body': {
            'status': 'success',
            'data': {'post': 1, 'blog': 1, 'image': 0, 'credits': 0, 'words_balance': 5}
          }
        };
      }
      asked = true;
      return {'statusCode': 400, 'body': {'status': 'error', 'message': 'رصيد الذكاء الاصطناعي غير كافٍ'}};
    };
    addTearDown(() => aiRequest = (endpoint, {body}) async => throw StateError('no request expected'));

    t.view.physicalSize = const Size(1170, 1400);
    t.view.devicePixelRatio = 3.0;
    addTearDown(t.view.reset);

    await t.pumpWidget(EasyLocalization(
      supportedLocales: const [Locale('ar', 'SA')],
      path: 'assets/translations',
      fallbackLocale: const Locale('ar', 'SA'),
      startLocale: const Locale('ar', 'SA'),
      child: Builder(builder: (context) {
        return MaterialApp(
          theme: ThemeData.dark(),
          locale: const Locale('ar', 'SA'),
          localizationsDelegates: context.localizationDelegates,
          supportedLocales: context.supportedLocales,
          home: Directionality(
            textDirection: ui.TextDirection.rtl,
            child: const Scaffold(
                body: RepaintBoundary(key: ValueKey('frame'), child: AiComposeSheet())),
          ),
        );
      }),
    ));
    for (var i = 0; i < 30; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
      await t.pump(const Duration(milliseconds: 40));
      if (find.byKey(const ValueKey('ai_prompt')).evaluate().isNotEmpty) break;
    }
    await t.pump(const Duration(milliseconds: 150));

    /* the cost is on screen before anything is charged: three credits a word, five words left */
    expect(find.byKey(const ValueKey('ai_cost_line')), findsOneWidget);
    expect(find.text('3 نقطة لكل كلمة · المتبقي 5 كلمة'), findsOneWidget);

    expect(find.byKey(const ValueKey('ai_no_credit')), findsOneWidget);
    final write = t.widget<FilledButton>(find.byKey(const ValueKey('ai_write')));
    expect(write.onPressed, isNull, reason: 'a balance under one generation cannot write');

    final buy = find.byKey(const ValueKey('ai_buy_soon'));
    expect(buy, findsOneWidget, reason: 'the way to get credit is shown, not implied');
    expect(t.widget<FilledButton>(buy).onPressed, isNull,
        reason: 'buying is switched off until the owner settles Play Billing');

    await t.tap(buy, warnIfMissed: false);
    await t.pump(const Duration(milliseconds: 50));
    expect(asked, isFalse, reason: 'nothing reached the generation route');

    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('/downloads/ai_sheet_nocredit.png').writeAsBytes(bytes!.buffer.asUint8List());
    });
  });
}
