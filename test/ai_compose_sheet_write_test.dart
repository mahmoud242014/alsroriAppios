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

  testWidgets('a written text comes back to the composer', (t) async {
    aiRequest = (endpoint, {body}) async {
      if (endpoint == 'feed/ai/options') {
        return answer(200, {
          'status': 'success',
          'data': {'post': 1, 'blog': 1, 'image': 0, 'credits': 0, 'words_balance': 400}
        });
      }
      return answer(200, {
        'status': 'success',
        'data': {'text': 'القهوة أول ما تفتح عينك.'}
      });
    };

    t.view.physicalSize = const Size(1170, 1200);
    t.view.devicePixelRatio = 3.0;
    addTearDown(t.view.reset);
    await t.pumpWidget(app(const AiComposeSheet()));
    await settle(t, find.byKey(const ValueKey('ai_prompt')));
    await t.pump(const Duration(milliseconds: 200));
    expect(find.byType(TextField), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('ai_prompt')), 'اكتب عن القهوة');
    await t.tap(find.byKey(const ValueKey('ai_write')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 80));
    expect(find.byKey(const ValueKey('ai_written')), findsOneWidget);
    expect(find.text('القهوة أول ما تفتح عينك.'), findsOneWidget);
    expect(find.byKey(const ValueKey('ai_insert')), findsOneWidget);
    expect(find.byKey(const ValueKey('ai_error')), findsNothing);
  });
}

