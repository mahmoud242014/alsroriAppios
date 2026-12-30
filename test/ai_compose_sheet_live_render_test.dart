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

/// The sheet with a text the site actually wrote.
///
/// `test/fixtures/ai_generated_text.txt` is the exact `data.text` that `POST feed/ai/text` answered
/// for account 227 on 2026-12-30 with the prompt below: a real generation, not a mock string. The
/// balance is the site's answer after it (`ai_credits: 152`, `words_balance: 50`).
void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
    await loadAppFonts();
    await loadIconFont();
  });

  testWidgets('a text the site wrote sits in the sheet, ready to add', (t) async {
    final written = File('test/fixtures/ai_generated_text.txt').readAsStringSync().trim();
    expect(written, isNotEmpty, reason: 'the fixture is the site\'s own answer');

    aiRequest = (endpoint, {body}) async {
      if (endpoint == 'feed/ai/options') {
        return {
          'statusCode': 200,
          'body': {
            'status': 'success',
            'data': {'post': 1, 'blog': 1, 'image': 0, 'credits': 152, 'words_balance': 50}
          }
        };
      }
      expect(body, {'prompt': 'اكتب بوست قصير عن قهوة الصباح في القاهرة'});
      return {
        'statusCode': 200,
        'body': {
          'status': 'success',
          'data': {'text': written, 'ai_credits': 152, 'words_balance': 50}
        }
      };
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
            child: Scaffold(
              body: RepaintBoundary(key: const ValueKey('frame'), child: const AiComposeSheet()),
            ),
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
    await t.enterText(
        find.byKey(const ValueKey('ai_prompt')), 'اكتب بوست قصير عن قهوة الصباح في القاهرة');
    await t.tap(find.byKey(const ValueKey('ai_write')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));

    expect(find.byKey(const ValueKey('ai_written')), findsOneWidget);
    expect(find.byKey(const ValueKey('ai_error')), findsNothing);

    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('/downloads/ai_sheet_written.png').writeAsBytes(bytes!.buffer.asUint8List());
    });
  });
}
