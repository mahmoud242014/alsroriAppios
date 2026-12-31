import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/providers/identity_provider.dart';
import 'package:alsrori_app/providers/system_provider.dart';
import 'package:alsrori_app/screens/chats/chats_screen.dart';
import 'package:alsrori_app/screens/conversation/components/chat_message.dart';
import 'package:alsrori_app/utilities/chat_identity.dart';
import 'package:alsrori_app/utilities/managed_pages.dart';
import 'package:alsrori_app/widgets/identity_picker.dart';
import 'package:alsrori_app/widgets/page_identity_strip.dart';
import 'package:alsrori_app/widgets/profile_avatar.dart';

import 'support/app_fonts.dart';

/// The pictures Main asked for: a page's message over a conversation, the strip that says whose name
/// is speaking, and the page's own inbox tab. Drawn with the real page logo's bytes, at phone size,
/// so the render is what the phone will draw.
class _Disk extends AssetLoader {
  const _Disk();
  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async =>
      Map<String, dynamic>.from(jsonDecode(
          await File('$path/${locale.languageCode}-${locale.countryCode}.json')
              .readAsString()) as Map);
}

const _page = ManagedPage(id: '12', name: 'Alsrori', picture: 'https://alsrori.com/page-logo.png');

class _FixedIdentity extends IdentityNotifier {
  _FixedIdentity(this.page);
  final ManagedPage? page;
  @override
  ManagedPage? build() => page;
}

/// A time the app draws as "12 minutes ago": a fixed timestamp in the file would read as a future
/// time whenever the test ran before it, and a render is only honest when its clocks are past.
String _ago(int minutes) => DateTime.now()
    .toUtc()
    .subtract(Duration(minutes: minutes))
    .toIso8601String()
    .replaceFirst('T', ' ')
    .substring(0, 19);

Map<String, dynamic> _pageMessage({bool mine = false, String text = ''}) => {
      'message_id': '${mine ? 66 : 55}',
      'user_id': '7',
      'user_name': 'mahmoud',
      'user_fullname': 'محمود علي',
      'user_picture': '',
      'message_decoded': text,
      'image': '',
      'video': '',
      'voice_note': '',
      'time': _ago(mine ? 3 : 14),
      'reactions': <String, dynamic>{},
      'reactions_total_count': 0,
      'post': null,
      'page_id': '12',
      'page_name': 'Alsrori',
      'page_picture': 'https://alsrori.com/page-logo.png',
    };

Map<String, dynamic> _personMessage() => {
      'message_id': '44',
      'user_id': '9',
      'user_name': 'omar',
      'user_fullname': 'عمر خالد',
      'user_picture': '',
      'message_decoded': 'تمام، هستنى الرد',
      'image': '',
      'video': '',
      'voice_note': '',
      'time': _ago(9),
      'reactions': <String, dynamic>{},
      'reactions_total_count': 0,
      'post': null,
    };

Future<Uint8List> _logoBytes() => File('test/fixtures/alsrori_page_logo.png').readAsBytes();

void main() {
  late Uint8List logo;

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
    logo = await _logoBytes();
    /* the real page logo, handed to every avatar: a letter where a page's picture belongs would be
       a defect in the render, not a test detail */
    profileAvatarImageProvider = (url) => MemoryImage(logo);
    identityAvatarImageProvider = (url) => MemoryImage(logo);
  });

  tearDownAll(() {
    profileAvatarImageProvider = null;
    identityAvatarImageProvider = null;
  });

  testWidgets('a conversation written as a page', (t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);

    await t.pumpWidget(ProviderScope(
      overrides: [
        systemProvider.overrideWithValue({
          'system_uploads': 'https://example.invalid/uploads',
          'reactions_enabled': <String, dynamic>{},
        }),
        activeIdentityProvider.overrideWith(() => _FixedIdentity(_page)),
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
            theme: ThemeData(brightness: Brightness.dark, fontFamily: 'Tajawal', useMaterial3: true),
            locale: context.locale,
            localizationsDelegates: context.localizationDelegates,
            supportedLocales: context.supportedLocales,
            home: Directionality(
              textDirection: ui.TextDirection.rtl,
              child: RepaintBoundary(
                key: const ValueKey('frame'),
                child: Scaffold(
                  appBar: AppBar(
                    title: const Row(children: [
                      ProfileAvatar(
                          imageUrl: 'https://alsrori.com/page-logo.png',
                          radius: 18,
                          name: 'Alsrori'),
                      SizedBox(width: 10),
                      Text('Alsrori', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                    ]),
                  ),
                  body: Column(children: [
                    const PageIdentityStrip(
                      stripKey: 'chat_page_strip',
                      textKey: 'chat_page_strip_text',
                      backKey: 'chat_back_to_me',
                      showAvatar: true,
                      dense: true,
                      margin: EdgeInsets.fromLTRB(12, 6, 12, 0),
                    ),
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.only(top: 10),
                        children: [
                          ChatMessage(
                              message: _pageMessage(text: 'أهلاً بيك، الصفحة بترد عليك من هنا'),
                              isCurrentUser: false,
                              isMultipleRecipients: false,
                              onReact: () {}),
                          ChatMessage(
                              message: _personMessage(),
                              isCurrentUser: false,
                              isMultipleRecipients: false,
                              onReact: () {}),
                          ChatMessage(
                              message: _pageMessage(mine: true, text: 'تحت أمرك في أي وقت'),
                              isCurrentUser: true,
                              isMultipleRecipients: false,
                              onReact: () {}),
                        ],
                      ),
                    ),
                  ]),
                ),
              ),
            ),
          ),
        ),
      ),
    ));

    for (var i = 0; i < 14; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await t.pump(const Duration(milliseconds: 40));
    }
    await t.runAsync(() => precacheImage(MemoryImage(logo), t.element(find.byKey(const ValueKey('frame')))));
    await t.pump();

    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('/downloads/chat_page_identity.png').writeAsBytes(bytes!.buffer.asUint8List());
    });

    expect(find.text('أنت تتصرف باسم صفحة Alsrori'), findsOneWidget);
    expect(find.text('Alsrori'), findsWidgets);
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(seconds: 2));
  });

  testWidgets('the page\'s own inbox, beside the person\'s', (t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);

    final rows = <Map<String, dynamic>>[
      {
        'conversation_id': '71',
        'name': 'عمر خالد',
        'picture': '',
        'page_id': '12',
        'page_name': 'Alsrori',
        'last_message': 'ممكن أعرف سعر الباقة؟',
        'last_message_time': _ago(6),
        'last_message_id': '385',
        'unread': 2,
      },
      {
        'conversation_id': '72',
        'name': 'سارة',
        'picture': '',
        'page_id': '12',
        'page_name': 'Alsrori',
        'last_message': {
          'message_decoded': 'شكراً على الرد',
          'message_orginal_decoded': 'شكراً على الرد',
          'time': _ago(41),
        },
        'seen': '1',
        'time': _ago(41),
        'unread': 0,
      },
      {
        'conversation_id': '73',
        'name': 'خالد',
        'picture': '',
        'last_message': 'كلام شخصي',
        'last_message_time': _ago(120),
        'unread': 0,
      },
    ];

    await t.pumpWidget(ProviderScope(
      overrides: [
        systemProvider.overrideWithValue({
          'system_uploads': 'https://example.invalid/uploads',
          'reactions_enabled': <String, dynamic>{},
        }),
        activeIdentityProvider.overrideWith(() => _FixedIdentity(_page)),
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
            theme: ThemeData(brightness: Brightness.dark, fontFamily: 'Tajawal', useMaterial3: true),
            locale: context.locale,
            localizationsDelegates: context.localizationDelegates,
            supportedLocales: context.supportedLocales,
            home: Directionality(
              textDirection: ui.TextDirection.rtl,
              child: RepaintBoundary(
                key: const ValueKey('frame'),
                child: ChatsScreen(
                  initialPageConversations: rows.where((r) => r.containsKey('page_id')).toList(),
                  initialConversations: rows.where((r) => !r.containsKey('page_id')).toList(),
                ),
              ),
            ),
          ),
        ),
      ),
    ));

    for (var i = 0; i < 10; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump(const Duration(milliseconds: 40));
    }

    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('/downloads/chats_page_inbox.png').writeAsBytes(bytes!.buffer.asUint8List());
    });

    expect(find.byKey(const Key('chats_page_tabs')), findsOneWidget);
    expect(find.text('رسائل الصفحة'), findsOneWidget);
    expect(find.text('ممكن أعرف سعر الباقة؟'), findsWidgets);
    expect(find.text('لا رسائل بعد'), findsNothing, reason: 'a row with a real last message shows it');
    expect(find.text('كلام شخصي'), findsNothing,
        reason: 'the person\'s own conversation is not in the page\'s inbox');
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(seconds: 2));
  });

  testWidgets('the live thread with page 6, as the site answered it', (t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);

    /* the rows GET /chat/page/thread?page_id=6 answered on 31/12 at 08:07:56, unchanged */
    final live = <Map<String, dynamic>>[
      {
        'message_id': 391,
        'user_id': 227,
        'page_id': 6,
        'page_name': 'QA Inbox',
        'page_picture': 'https://alsrori.com/page-logo.png',
        'message': 'أهلاً بك، الباقات متاحة على الموقع الآن',
        'image': '',
        'video': '',
        'voice_note': '',
        'time': _ago(2),
        'is_page': true,
        'message_decoded': 'أهلاً بك، الباقات متاحة على الموقع الآن',
        'reactions': <String, dynamic>{},
        'reactions_total_count': 0,
      },
      {
        'message_id': 390,
        'user_id': 227,
        'page_id': null,
        'page_name': null,
        'page_picture': '',
        'message': 'استفسار من العضو عن الباقات المتاحة',
        'image': '',
        'video': '',
        'voice_note': '',
        'time': _ago(3),
        'is_page': false,
        'message_decoded': 'استفسار من العضو عن الباقات المتاحة',
        'reactions': <String, dynamic>{},
        'reactions_total_count': 0,
      },
      {
        'message_id': 389,
        'user_id': 227,
        'page_id': null,
        'page_name': null,
        'page_picture': '',
        'message': 'رسالة ثانية من العضو في نفس المحادثة',
        'image': '',
        'video': '',
        'voice_note': '',
        'time': _ago(4),
        'is_page': false,
        'message_decoded': 'رسالة ثانية من العضو في نفس المحادثة',
        'reactions': <String, dynamic>{},
        'reactions_total_count': 0,
      },
    ];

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
        child: Builder(
          builder: (context) => MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: ThemeData(brightness: Brightness.dark, fontFamily: 'Tajawal', useMaterial3: true),
            locale: context.locale,
            localizationsDelegates: context.localizationDelegates,
            supportedLocales: context.supportedLocales,
            home: Directionality(
              textDirection: ui.TextDirection.rtl,
              child: RepaintBoundary(
                key: const ValueKey('frame'),
                child: Scaffold(
                  appBar: AppBar(
                    title: const Row(children: [
                      ProfileAvatar(
                          imageUrl: 'https://alsrori.com/page-logo.png',
                          radius: 18,
                          name: 'QA Inbox'),
                      SizedBox(width: 10),
                      Text('QA Inbox', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                    ]),
                  ),
                  body: ListView(
                    padding: const EdgeInsets.only(top: 10),
                    children: [
                      /* the site answers newest first; the screen draws oldest at the top, and the
                         member's own words on the right, the page's on the left */
                      for (final m in live.reversed)
                        ChatMessage(
                            message: m,
                            isCurrentUser: !messageIsFromPage(m),
                            isMultipleRecipients: false,
                            onReact: () {}),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ));

    for (var i = 0; i < 14; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await t.pump(const Duration(milliseconds: 40));
    }
    await t.runAsync(() => precacheImage(MemoryImage(logo), t.element(find.byKey(const ValueKey('frame')))));
    await t.pump();

    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('/downloads/chat_page_live_thread.png').writeAsBytes(bytes!.buffer.asUint8List());
    });

    expect(find.text('أهلاً بك، الباقات متاحة على الموقع الآن'), findsOneWidget);
    expect(find.text('QA Inbox'), findsWidgets, reason: 'the page names its own reply');
    /* the two directions are on two sides: the page's reply sits left, the member's words right */
    final pageText = t.getTopLeft(find.text('أهلاً بك، الباقات متاحة على الموقع الآن'));
    final memberText = t.getTopRight(find.text('استفسار من العضو عن الباقات المتاحة'));
    expect(pageText.dx < 60, isTrue,
        reason: 'the page speaks from the left edge, with its picture beside it');
    expect(memberText.dx > 260, isTrue, reason: 'the member speaks from the right edge');
    final newest = t.getCenter(find.text('أهلاً بك، الباقات متاحة على الموقع الآن')).dy;
    final oldest = t.getCenter(find.text('رسالة ثانية من العضو في نفس المحادثة')).dy;
    expect(oldest < newest, isTrue, reason: 'the oldest message is at the top');
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(seconds: 2));
  });
}
