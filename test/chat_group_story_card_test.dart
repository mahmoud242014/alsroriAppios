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
import 'package:alsrori_app/widgets/story_ref_card.dart';

import 'support/app_fonts.dart';

class _Disk extends AssetLoader {
  const _Disk();
  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async =>
      Map<String, dynamic>.from(jsonDecode(
          await File('$path/${locale.languageCode}-${locale.countryCode}.json')
              .readAsString()) as Map);
}

Map<String, dynamic> _reply({Map<String, dynamic>? storyCard}) => {
      'message_id': '298',
      'user_id': '2',
      'user_name': 'ahmed',
      'user_fullname': 'أحمد سالم',
      'user_picture': '',
      'user_verified': '0',
      'message_decoded': 'شكرًا على القصة',
      'message_orginal_decoded': 'شكرًا على القصة',
      'image': '',
      'video': '',
      'voice_note': '',
      'time': '2026-12-22 09:00:00',
      'reactions': <String, dynamic>{},
      'reactions_total_count': 0,
      'post': null,
      'story_card': storyCard,
    };

Map<String, dynamic> _card({bool alive = true}) => <String, dynamic>{
      'media_id': 68,
      'story_id': 35,
      'source': 'photos/story-68.jpg',
      'is_video': false,
      'text': '',
      'owner_name': 'أحمد سالم',
      'owner_url': 'https://alsrori.com/ahmed',
      'alive': alive,
    };

Future<void> _pump(WidgetTester t, List<Map<String, dynamic>> messages) async {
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
            body: ListView(
              children: [
                for (final m in messages)
                  ChatMessage(
                    message: m,
                    isCurrentUser: false,
                    isMultipleRecipients: true,
                    onReact: () {},
                  ),
              ],
            ),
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

  setUp(() {
    /* no network in a test: the card's thumbnail comes from a file */
    final bytes = File('test/fixtures_frame_thumb.png').readAsBytesSync();
    storyRefImageProvider = (url) => MemoryImage(bytes);
  });

  tearDown(() => storyRefImageProvider = null);

  testWidgets('a group thread draws the story card on the reply that answered it', (t) async {
    await _pump(t, [
      _reply(storyCard: _card()),
      _reply(), // an ordinary message in the same group
    ]);

    expect(find.byKey(const ValueKey('story_ref_caption')), findsOneWidget);
    expect(find.text('قصة'), findsOneWidget);
    expect(find.text(' · أحمد سالم'), findsOneWidget);
  });

  testWidgets('an expired story in a group keeps its faded card', (t) async {
    await _pump(t, [_reply(storyCard: _card(alive: false))]);

    expect(find.text('قصة منتهية'), findsOneWidget);
  });

  testWidgets('a sender with no picture shows the first letter of his name', (t) async {
    await _pump(t, [_reply(storyCard: _card())]);

    expect(find.byKey(const ValueKey('avatar_initial')), findsOneWidget);
    expect(find.text('أ'), findsOneWidget);
  });
}
