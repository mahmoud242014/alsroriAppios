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

Map<String, dynamic> answer(int code, Object? body) => {'statusCode': code, 'body': body};

Widget app(Widget child) => EasyLocalization(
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
              body: RepaintBoundary(key: const ValueKey('frame'), child: child),
            ),
          ),
        );
      }),
    );


Future<void> settle(WidgetTester t, Finder until) async {
  for (var i = 0; i < 30; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
    await t.pump(const Duration(milliseconds: 40));
    if (until.evaluate().isNotEmpty) return;
  }
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
    await loadAppFonts();
    await loadIconFont();
  });

  tearDown(() {
    aiRequest = (endpoint, {body}) async => throw StateError('no request expected');
  });

  testWidgets('a refusal shows the site\'s own sentence, not a friendly invention', (t) async {
    aiRequest = (endpoint, {body}) async {
      if (endpoint == 'feed/ai/options') {
        return answer(200, {
          'status': 'success',
          /* a balance that can pay for a generation, so the button is live and the site's own
             refusal is what the sheet has to show */
          'data': {'post': 1, 'blog': 1, 'image': 0, 'credits': 300, 'words_balance': 100}
        });
      }
      /* the answer account 227 gets today, measured against the live route */
      return answer(400, {'status': 'error', 'message': 'رصيد الذكاء الاصطناعي غير كافٍ'});
    };

    t.view.physicalSize = const Size(1170, 1200);
    t.view.devicePixelRatio = 3.0;
    addTearDown(t.view.reset);

    await t.pumpWidget(app(const AiComposeSheet()));
    await settle(t, find.byKey(const ValueKey('ai_prompt')));
    await t.enterText(find.byKey(const ValueKey('ai_prompt')), 'اكتب بوست عن القهوة');
    await t.tap(find.byKey(const ValueKey('ai_write')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));

    expect(find.byKey(const ValueKey('ai_error')), findsOneWidget);
    expect(find.text('رصيد الذكاء الاصطناعي غير كافٍ'), findsOneWidget);
    expect(find.byKey(const ValueKey('ai_written')), findsNothing);

    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('/downloads/ai_sheet_refused.png').writeAsBytes(bytes!.buffer.asUint8List());
    });
  });
}
