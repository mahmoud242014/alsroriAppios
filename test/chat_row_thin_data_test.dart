import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/common/themes.dart';
import 'package:alsrori_app/screens/chats/components/conversation_item.dart';

import 'support/app_fonts.dart';

class _Disk extends AssetLoader {
  const _Disk();
  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async =>
      Map<String, dynamic>.from(jsonDecode(
          await File('$path/${locale.languageCode}-${locale.countryCode}.json')
              .readAsString()) as Map);
}

Map<String, dynamic> _row({Object? last = const {'message_orginal_decoded': 'مرحبا', 'image': '', 'video': '', 'voice_note': ''}, Object? picture = 'https://example.invalid/a.jpg', bool verified = false}) => {
      'conversation_id': '77',
      'name': 'Nada Hany',
      'picture': picture,
      'seen': '1',
      'unread_messages': 0,
      'multiple_recipients': false,
      'user_verified': verified ? '1' : '0',
      'last_message': last,
      'time': '2026-12-20 04:00:00',
    };

Future<void> _pumpRow(WidgetTester t, Map<String, dynamic> row, String out) async {
  t.view.physicalSize = const Size(393 * 3, 200 * 3);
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
          theme: appTheme(context: context, isDark: true),
          locale: context.locale,
          localizationsDelegates: [
            ...context.localizationDelegates,
            GlobalMaterialLocalizations.delegate,
          ],
          supportedLocales: const [Locale('ar', 'SA')],
          home: Directionality(
            textDirection: ui.TextDirection.rtl,
            child: Scaffold(
              body: ListView(children: [ConversationItem(conversation: row)]),
            ),
          ),
        ),
      );
    }),
  ));
  for (var i = 0; i < 40 && find.text('Nada Hany').evaluate().isEmpty; i++) {
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 30)));
    await t.pump(const Duration(milliseconds: 60));
  }
  expect(t.takeException(), isNull);
  expect(find.text('Nada Hany'), findsOneWidget);
  final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
  await t.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2.0);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    await File(out).writeAsBytes(bytes!.buffer.asUint8List());
  });
}

void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIconFont();
    SharedPreferences.setMockInitialValues({'x-lang': 'ar'});
    TestWidgetsFlutterBinding.ensureInitialized();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync().path,
    );
    await EasyLocalization.ensureInitialized();
  });

  testWidgets('a conversation with no last message says so instead of throwing', (t) async {
    await _pumpRow(t, _row(last: null), '/downloads/chat_row_no_last_message.png');
    expect(find.textContaining('لا رسائل بعد'), findsOneWidget);
  });

  testWidgets('a conversation with a partial last message draws', (t) async {
    await _pumpRow(t, _row(last: const {'message_orginal_decoded': 'اختبار'}), '/downloads/chat_row_partial.png');
  });

  testWidgets('a conversation with no picture draws a neutral avatar', (t) async {
    await _pumpRow(t, _row(picture: null), '/downloads/chat_row_no_picture.png');
  });

  testWidgets('a full row still draws its text, photo line and time', (t) async {
    await _pumpRow(t, _row(last: const {'image': 'x', 'video': '', 'voice_note': '', 'message_orginal_decoded': ''}), '/downloads/chat_row_photo.png');
    expect(find.textContaining('صورة'), findsOneWidget);
  });
  testWidgets('a verified account keeps its blue check beside its name in the list', (t) async {
    await _pumpRow(t, _row(verified: true), '/downloads/chat_row_verified.png');
    expect(find.byIcon(Icons.verified), findsOneWidget);
    final name = t.getRect(find.text('Nada Hany'));
    final tick = t.getRect(find.byIcon(Icons.verified));
    expect(tick.center.dy, closeTo(name.center.dy, 4),
        reason: 'the check sits on the name line, not under it');
    expect((tick.center.dx - name.center.dx).abs(), lessThan(120));
  });

  testWidgets('an unverified account shows no check at all', (t) async {
    await _pumpRow(t, _row(), '/downloads/chat_row_unverified.png');
    expect(find.byIcon(Icons.verified), findsNothing);
  });

}
