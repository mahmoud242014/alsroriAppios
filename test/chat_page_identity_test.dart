import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/providers/identity_provider.dart';
import 'package:alsrori_app/providers/system_provider.dart';
import 'package:alsrori_app/screens/chats/chats_screen.dart';
import 'package:alsrori_app/screens/conversation/components/chat_message.dart';
import 'package:alsrori_app/utilities/managed_pages.dart';
import 'package:alsrori_app/widgets/page_identity_strip.dart';

import 'support/app_fonts.dart';

/// Speaking as a page, in the two places it can be forgotten: the top of a conversation, and the
/// name over a message. The site's own shape is the target: the page's name in the site's blue
/// over its words, and the strip that says whose name the next word goes out under.
class _Disk extends AssetLoader {
  const _Disk();
  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async =>
      Map<String, dynamic>.from(jsonDecode(
          await File('$path/${locale.languageCode}-${locale.countryCode}.json')
              .readAsString()) as Map);
}

const _page = ManagedPage(
    id: '12',
    name: 'Alsrori',
    picture: '');

/// A page already in use when the screen opens, so the test asks what the screen draws rather than
/// what a tap does.
class _FixedIdentity extends IdentityNotifier {
  _FixedIdentity(this.page);
  final ManagedPage? page;
  @override
  ManagedPage? build() => page;
}

Map<String, dynamic> _message({
  bool mine = false,
  bool page = true,
  String pagePicture = '',
}) =>
    {
      'message_id': '55',
      'user_id': '7',
      'user_name': 'mahmoud',
      'user_fullname': 'محمود علي',
      'user_picture': '',
      'message_decoded': 'أهلاً بيك في صفحتنا',
      'image': '',
      'video': '',
      'voice_note': '',
      'time': '2026-12-31 09:00:00',
      'reactions': <String, dynamic>{},
      'reactions_total_count': 0,
      'post': null,
      if (page) 'page_id': '12',
      if (page) 'page_name': 'Alsrori',
      if (page) 'page_picture': pagePicture,
      'mine': mine,
    };

Widget _app(Widget child, {ManagedPage? identity = _page}) => ProviderScope(
      overrides: [
        systemProvider.overrideWithValue({
          'system_uploads': 'https://example.invalid/uploads',
          'reactions_enabled': <String, dynamic>{},
        }),
        if (identity != null) activeIdentityProvider.overrideWith(() => _FixedIdentity(identity)),
      ],
      child: EasyLocalization(
        supportedLocales: const [Locale('ar', 'SA')],
        path: 'assets/translations',
        assetLoader: const _Disk(),
        fallbackLocale: const Locale('ar', 'SA'),
        startLocale: const Locale('ar', 'SA'),
        child: Builder(
          builder: (context) => MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: ThemeData.light(),
            locale: context.locale,
            localizationsDelegates: context.localizationDelegates,
            supportedLocales: context.supportedLocales,
            home: Directionality(
              textDirection: ui.TextDirection.rtl,
              child: Scaffold(backgroundColor: Colors.white, body: child),
            ),
          ),
        ),
      ),
    );

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 10; i++) {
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

  group('the name over a page message', () {
    testWidgets('sits in the site blue, bold, with no badge repeating that it is a page', (t) async {
      await _app(
        ListView(children: [
          ChatMessage(message: _message(), isCurrentUser: false, isMultipleRecipients: false, onReact: () {}),
        ]),
      ).pumpWith(t);
      final name = t.widget<Text>(find.byKey(const Key('chat_sender_name')));
      expect(name.data, 'Alsrori');
      expect(name.style?.color, kPageNameInk);
      expect(name.style?.fontWeight, FontWeight.bold);
      expect(find.text('الصفحة'), findsNothing,
          reason: 'the name over the words is the whole mark; a badge beside it says it twice');
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump(const Duration(seconds: 2));
    });

    testWidgets('a message of mine written as a page carries the page name too', (t) async {
      await _app(
        ListView(children: [
          ChatMessage(message: _message(mine: true), isCurrentUser: true, isMultipleRecipients: false, onReact: () {}),
        ]),
      ).pumpWith(t);
      final name = t.widget<Text>(find.byKey(const Key('chat_own_page_name')));
      expect(name.data, 'Alsrori');
      expect(name.style?.color, kPageNameInk);
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump(const Duration(seconds: 2));
    });

    testWidgets('a message from a person has no page name over it', (t) async {
      await _app(
        ListView(children: [
          ChatMessage(message: _message(page: false), isCurrentUser: false, isMultipleRecipients: false, onReact: () {}),
        ]),
      ).pumpWith(t);
      expect(find.byKey(const Key('chat_own_page_name')), findsNothing);
      final names = t.widgetList<Text>(find.byKey(const Key('chat_sender_name')));
      for (final n in names) {
        expect(n.style?.color, isNot(kPageNameInk));
      }
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump(const Duration(seconds: 2));
    });
  });

  group('the strip at the top of a conversation', () {
    testWidgets('says whose name is speaking and takes him back to himself', (t) async {
      await _app(const PageIdentityStrip(
        stripKey: 'chat_page_strip',
        textKey: 'chat_page_strip_text',
        backKey: 'chat_back_to_me',
        showAvatar: true,
      )).pumpWith(t);
      expect(find.byKey(const ValueKey('chat_page_strip')), findsOneWidget);
      expect(find.text('أنت تتصرف باسم صفحة Alsrori'), findsOneWidget);
      expect(find.text('العودة إلى حسابك'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('chat_back_to_me')));
      await t.pump();
      expect(find.byKey(const ValueKey('chat_page_strip')), findsNothing,
          reason: 'back to the person means the strip goes with the identity');
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump(const Duration(seconds: 2));
    });

    testWidgets('draws nothing at all when no page is in use', (t) async {
      await _app(const PageIdentityStrip(), identity: null).pumpWith(t);
      expect(find.byKey(const ValueKey('identity_page_strip')), findsNothing);
      expect(find.text('العودة إلى حسابك'), findsNothing);
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump(const Duration(seconds: 2));
    });
  });

  group('which conversations belong to the page', () {
    test('a row naming the page is the page\'s, by id or by name', () {
      expect(isPageConversation({'conversation_id': '9', 'page_id': '12'}, _page), isTrue);
      expect(isPageConversation({'conversation_id': '9', 'page_name': 'Alsrori'}, _page), isTrue);
    });

    test('a row naming another page, or none, is not', () {
      expect(isPageConversation({'conversation_id': '9', 'page_id': '13'}, _page), isFalse);
      expect(isPageConversation({'conversation_id': '9', 'page_name': 'Someone else'}, _page), isFalse);
      expect(isPageConversation({'conversation_id': '9', 'name': 'عمر'}, _page), isFalse,
          reason: 'a row that says nothing about a page is the person\'s');
    });
  });
}

extension on Widget {
  Future<void> pumpWith(WidgetTester t) async {
    await t.pumpWidget(this);
    await _settle(t);
  }
}
