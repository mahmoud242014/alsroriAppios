import 'dart:io';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/common/themes.dart';
import 'package:alsrori_app/screens/chats/components/conversation_item.dart';

import 'support/app_fonts.dart';

/// What draws the small blue mark at the top of a chat avatar? This renders one real row, with the
/// app's fonts, so the answer is in the pixels and not in a guess.
void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await loadAppFonts();
    await loadIconFont();
    await EasyLocalization.ensureInitialized();
  });

  testWidgets('one chat row, light', (t) async {
    t.view.physicalSize = const Size(400, 200);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(EasyLocalization(
      supportedLocales: const [Locale('ar', 'SA')],
      path: 'assets/translations',
      fallbackLocale: const Locale('ar', 'SA'),
      startLocale: const Locale('ar', 'SA'),
      child: Builder(builder: (context) => ProviderScope(child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: appTheme(context: context, isDark: false),
        locale: const Locale('ar', 'SA'),
        localizationsDelegates: context.localizationDelegates,
        supportedLocales: context.supportedLocales,
        home: Directionality(
          textDirection: ui.TextDirection.rtl,
          child: Scaffold(
            body: RepaintBoundary(
              key: const ValueKey('frame'),
              child: ConversationItem(
                conversation: {
                  'conversation_id': '1',
                  'name': 'Mahmoud Aliali',
                  'user_name': 'mahmoud',
                  'picture': '',
                  'user_verified': '1',
                  'seen': false,
                  'unread_messages': 2,
                  'time': '2026-12-30 12:00:00',
                  'last_message': {'message_orginal_decoded': 'مرحبا'},
                },
              ),
            ),
          ),
        ),
      ))),
    ));
    await t.pump(const Duration(milliseconds: 300));
    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 3.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('/downloads/chat_row_probe.png').writeAsBytes(bytes!.buffer.asUint8List());
    });
  });
}
