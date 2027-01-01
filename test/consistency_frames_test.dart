import 'dart:io';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/common/themes.dart';
import 'package:alsrori_app/providers/system_provider.dart';
import 'package:alsrori_app/providers/user_provider.dart';
import 'package:alsrori_app/screens/chats/chats_screen.dart';
import 'package:alsrori_app/screens/settings/settings_screen.dart';

import 'support/app_fonts.dart';

/// The two screens the consistency pass is measured on, in the light build: the chats list with
/// rows in it, and the settings screen. Same size, same theme, so the numbers can be compared.
class _SeedUser extends UserNotifier {
  @override
  Map<String, dynamic> build() => {'user_id': '227', 'user_fullname': 'Call Test'};
}

String _ago(int minutes) => DateTime.now()
    .toUtc()
    .subtract(Duration(minutes: minutes))
    .toIso8601String()
    .replaceFirst('T', ' ')
    .substring(0, 19);

void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIconFont();
  });

  final rows = <Map<String, dynamic>>[
    {
      'conversation_id': '71', 'name': 'عمر خالد', 'picture': '', 'unread_messages': 2,
      'time': _ago(6),
      'last_message': {'message_orginal_decoded': 'ممكن أعرف سعر الباقة؟', 'time': _ago(6)},
    },
    {
      'conversation_id': '72', 'name': 'سارة', 'picture': '', 'seen': '1', 'time': _ago(41),
      'last_message': {'message_orginal_decoded': 'شكراً على الرد', 'time': _ago(41)},
    },
    {
      'conversation_id': '73', 'name': 'مطعم القاهرة', 'picture': '', 'seen': '1', 'time': _ago(120),
      'last_message': {'message_orginal_decoded': 'الطلب وصل', 'time': _ago(120)},
    },
  ];

  Future<void> shoot(WidgetTester t, Widget screen, String file) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    await t.pumpWidget(ProviderScope(
      overrides: [
        systemProvider.overrideWithValue(const <String, dynamic>{
          'system_uploads': 'https://example.invalid/uploads',
          'reactions_enabled': <String, dynamic>{},
          'chat_seen_enabled': '0',
        }),
        userProvider.overrideWith(_SeedUser.new),
      ],
      child: EasyLocalization(
        supportedLocales: const [Locale('ar', 'SA')],
        path: 'assets/translations',
        fallbackLocale: const Locale('ar', 'SA'),
        startLocale: const Locale('ar', 'SA'),
        child: Builder(
          builder: (context) => MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: appTheme(context: context, isDark: false),
            locale: context.locale,
            localizationsDelegates: context.localizationDelegates,
            supportedLocales: context.supportedLocales,
            home: Directionality(
              textDirection: ui.TextDirection.rtl,
              child: RepaintBoundary(key: ValueKey('frame-$file'), child: screen),
            ),
          ),
        ),
      ),
    ));
    for (var i = 0; i < 14; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump(const Duration(milliseconds: 40));
    }
    final boundary =
        t.renderObject<RenderRepaintBoundary>(find.byKey(ValueKey('frame-$file')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File(file).writeAsBytes(bytes!.buffer.asUint8List());
    });
  }

  testWidgets('the consistency screens', (t) async {
    await shoot(t, ChatsScreen(initialConversations: rows), '/downloads/consistency_chats_after.png');
    await shoot(t, const SettingsScreen(), '/downloads/consistency_settings_after.png');
    await shoot(t, const ChatsScreen(initialConversations: []), '/downloads/consistency_empty_after.png');
  });
}
