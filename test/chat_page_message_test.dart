import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/providers/system_provider.dart';
import 'package:alsrori_app/screens/conversation/components/chat_message.dart';

import 'support/app_fonts.dart';

/// A message the site stored as a page's: the row carries page_id, page_name and page_picture, and
/// the person on the other end must see the page, not the admin behind it.
class _Disk extends AssetLoader {
  const _Disk();
  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async =>
      Map<String, dynamic>.from(jsonDecode(
          await File('$path/${locale.languageCode}-${locale.countryCode}.json')
              .readAsString()) as Map);
}

Map<String, dynamic> _pageMessage({bool withSenderType = false}) => {
      'message_id': '901',
      'user_id': '7',
      'user_name': 'mahmoud',
      'user_fullname': 'محمود علي',
      'user_picture': '',
      'user_verified': '0',
      'message_decoded': 'أهلاً بيك في صفحتنا',
      'message_orginal_decoded': 'أهلاً بيك في صفحتنا',
      'image': '',
      'video': '',
      'voice_note': '',
      'time': '2026-12-31 09:00:00',
      'reactions': <String, dynamic>{},
      'reactions_total_count': 0,
      'post': null,
      /* what the site writes on an as_page message */
      'page_id': '1',
      'page_name': 'Alsrori',
      /* no picture in this test: the question is which name the row shows, and a network avatar
         would leave its own clock running past the frame */
      'page_picture': '',
      if (withSenderType) 'sender_type': 'page',
    };

Future<void> _pump(WidgetTester t, Map<String, dynamic> message) async {
  await t.pumpWidget(ProviderScope(
    overrides: [
      systemProvider.overrideWithValue({
        'system_uploads': 'https://example.invalid/uploads',
        'reactions_enabled': <String, dynamic>{},
      }),
    ],
    child: EasyLocalization(
      supportedLocales: const [Locale('ar', 'SA')],
      path: 'assets/translations',
      assetLoader: const _Disk(),
      fallbackLocale: const Locale('ar', 'SA'),
      startLocale: const Locale('ar', 'SA'),
      child: Builder(builder: (context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData.light(),
        locale: context.locale,
        localizationsDelegates: context.localizationDelegates,
        supportedLocales: context.supportedLocales,
        home: Directionality(
          textDirection: ui.TextDirection.rtl,
          child: Scaffold(
            backgroundColor: Colors.white,
            body: ListView(children: [
              ChatMessage(
                  message: message,
                  isCurrentUser: false,
                  isMultipleRecipients: true,
                  onReact: () {}),
            ]),
          ),
        ),
      )),
    ),
  ));
  for (var i = 0; i < 12; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await t.pump(const Duration(milliseconds: 40));
  }
}

void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIconFont();
    SharedPreferences.setMockInitialValues({'x-lang': 'ar'});
    await EasyLocalization.ensureInitialized();
    TestWidgetsFlutterBinding.ensureInitialized();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync().path,
    );
  });

  testWidgets('the row carries the page id and name, and the bubble says Alsrori', (t) async {
    await _pump(t, _pageMessage());
    expect(find.text('Alsrori'), findsWidgets, reason: 'the sender line is the page');
    expect(find.text('محمود علي'), findsNothing,
        reason: 'the admin behind the page is not the sender anyone should see');
    expect(find.text('أهلاً بيك في صفحتنا'), findsOneWidget);
    /* the bubble starts a clock of its own; let the tree go before the framework checks timers */
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(seconds: 2));
  });

  testWidgets('a sender_type row reads the same way', (t) async {
    await _pump(t, _pageMessage(withSenderType: true));
    expect(find.text('Alsrori'), findsWidgets);
    expect(find.text('محمود علي'), findsNothing);
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(seconds: 2));
  });
}
