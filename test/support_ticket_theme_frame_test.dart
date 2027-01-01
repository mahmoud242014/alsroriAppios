import 'dart:io';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/common/themes.dart';
import 'package:alsrori_app/providers/system_provider.dart';
import 'package:alsrori_app/screens/feed/support_screens.dart';

import 'support/app_fonts.dart';

/// The support ticket thread in both themes: the screen that had a light-only panel and black
/// text, so the dark theme drew black words on a dark page.
void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIconFont();
    supportApi = (endpoint,
            {method = 'GET', Map<String, dynamic>? body, Map<String, dynamic>? query}) async =>
        {
          'statusCode': 200,
          'body': {
            'status': 'success',
            'data': {
              'ticket': {
                'ticket_id': 1,
                'subject': 'طلب تجربة للثيم',
                'status': 'opened',
                'text': 'هذا نص التذكرة كما يكتبه العضو، بسطرين حتى يظهر الخط كاملاً في الصورة.',
                'replies_count': 2,
              },
              'replies': [
                {
                  'reply_id': 1, 'mine': true, 'author': 'me',
                  'text': 'هذا رد العضو على التذكرة، بنفس طول الرد الحقيقي تقريباً.',
                },
                {
                  'reply_id': 2, 'mine': false, 'author': 'Support Agent',
                  'text': 'وهذا رد فريق الدعم، ويجب أن يُقرأ في الوضعين.',
                },
              ],
            },
          },
        };
  });

  tearDownAll(() {
    supportApi = (endpoint,
            {method = 'GET', Map<String, dynamic>? body, Map<String, dynamic>? query}) =>
        throw UnimplementedError();
  });

  Future<void> shoot(WidgetTester t, bool isDark, String file) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    await t.pumpWidget(ProviderScope(
      overrides: [
        systemProvider.overrideWithValue(const <String, dynamic>{}),
      ],
      child: EasyLocalization(
        supportedLocales: const [Locale('ar', 'SA')],
        path: 'assets/translations',
        fallbackLocale: const Locale('ar', 'SA'),
        startLocale: const Locale('ar', 'SA'),
        child: Builder(
          builder: (context) => MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: appTheme(context: context, isDark: isDark),
            locale: context.locale,
            localizationsDelegates: context.localizationDelegates,
            supportedLocales: context.supportedLocales,
            home: Directionality(
              textDirection: ui.TextDirection.rtl,
              child: RepaintBoundary(
                  key: ValueKey('frame-$isDark'), child: const TicketScreen(ticketId: 1)),
            ),
          ),
        ),
      ),
    ));
    for (var i = 0; i < 16; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump(const Duration(milliseconds: 40));
    }
    final boundary =
        t.renderObject<RenderRepaintBoundary>(find.byKey(ValueKey('frame-$isDark')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File(file).writeAsBytes(bytes!.buffer.asUint8List());
    });
    expect(find.byKey(const Key('ticket_status')), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(seconds: 2));
  }

  testWidgets('the ticket thread in both themes', (t) async {
    await shoot(t, true, '/downloads/ticket_dark_after.png');
    await shoot(t, false, '/downloads/ticket_light_after.png');
  });
}
