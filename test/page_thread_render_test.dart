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

import 'package:alsrori_app/providers/system_provider.dart';
import 'package:alsrori_app/providers/user_provider.dart';
import 'package:alsrori_app/screens/conversation/conversation_screen.dart';
import 'package:alsrori_app/utilities/chat_identity.dart';
import 'package:alsrori_app/widgets/identity_picker.dart';
import 'package:alsrori_app/widgets/profile_avatar.dart';

import 'support/app_fonts.dart';

/// The two screens of a page conversation, drawn by the screens themselves: the member's thread
/// with the page, and the page's own inbox thread. The site's own answers from page 6 are handed in
/// through the seam the screen already reads, so what is drawn is the screen, not a mock of it.
class _Disk extends AssetLoader {
  const _Disk();
  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async =>
      Map<String, dynamic>.from(jsonDecode(
          await File('$path/${locale.languageCode}-${locale.countryCode}.json')
              .readAsString()) as Map);
}

class _SeedUser extends UserNotifier {
  @override
  Map<String, dynamic> build() => {'user_id': '227', 'user_fullname': 'Call Test'};
}

/// A time the app draws as "X ago". Fixed timestamps would read as future times, and a render is
/// only honest when its clocks are past.
String _ago(int minutes) => DateTime.now()
    .toUtc()
    .subtract(Duration(minutes: minutes))
    .toIso8601String()
    .replaceFirst('T', ' ')
    .substring(0, 19);

/// GET /chat/page/thread?page_id=6 answered this shape on 31/12 at 08:07:56: newest first.
final Map<String, dynamic> _thread = {
  'conversation_id': 58,
  'messages': [
    {
      'message_id': 391,
      'user_id': 227,
      'page_id': 6,
      'page_name': 'Test Page',
      'page_picture': 'https://alsrori.com/page-logo.png',
      'message': 'أهلاً بك، الباقات متاحة على الموقع الآن',
      'message_decoded': 'أهلاً بك، الباقات متاحة على الموقع الآن',
      'image': '',
      'video': '',
      'voice_note': '',
      'time': _ago(2),
      'is_page': true,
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
      'message_decoded': 'استفسار من العضو عن الباقات المتاحة',
      'image': '',
      'video': '',
      'voice_note': '',
      'time': _ago(3),
      'is_page': false,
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
      'message_decoded': 'رسالة ثانية من العضو في نفس المحادثة',
      'image': '',
      'video': '',
      'voice_note': '',
      'time': _ago(5),
      'is_page': false,
      'reactions': <String, dynamic>{},
      'reactions_total_count': 0,
    },
  ],
  'has_more': false,
};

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
    logo = await File('test/fixtures/alsrori_page_logo.png').readAsBytes();
    profileAvatarImageProvider = (url) => MemoryImage(logo);
    identityAvatarImageProvider = (url) => MemoryImage(logo);
    /* the screen reads the site through this seam; the answer is the site's own, unchanged */
    chatScreenApi = (endpoint, {queryParameters}) async {
      if (endpoint == 'chat/page/messages') {
        return {
          'statusCode': 200,
          'body': {
            'status': 'success',
            'data': (_thread['messages'] as List),
            'has_more': false,
          }
        };
      }
      if (endpoint == 'chat/page/thread') {
        return {'statusCode': 200, 'body': {'status': 'success', 'data': _thread}};
      }
      return {'statusCode': 200, 'body': {'status': 'success', 'data': const <String, dynamic>{}}};
    };
  });

  tearDownAll(() {
    profileAvatarImageProvider = null;
    identityAvatarImageProvider = null;
  });

  Future<void> shoot(WidgetTester t, Widget screen, String file,
      {bool dark = true}) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
      overrides: [
        systemProvider.overrideWithValue({
          'system_uploads': 'https://example.invalid/uploads',
          'reactions_enabled': <String, dynamic>{},
          'chat_seen_enabled': '0',
          'voice_notes_chat_enabled': '0',
          'chat_photos_enabled': '0',
          'chat_videos_enabled': '0',
        }),
        userProvider.overrideWith(_SeedUser.new),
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
            theme: ThemeData(
                brightness: dark ? Brightness.dark : Brightness.light,
                fontFamily: 'Tajawal',
                useMaterial3: true),
            locale: context.locale,
            localizationsDelegates: context.localizationDelegates,
            supportedLocales: context.supportedLocales,
            home: Directionality(
              textDirection: ui.TextDirection.rtl,
              child: RepaintBoundary(key: const ValueKey('frame'), child: screen),
            ),
          ),
        ),
      ),
    ));
    for (var i = 0; i < 16; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await t.pump(const Duration(milliseconds: 40));
    }
    await t.runAsync(
        () => precacheImage(MemoryImage(logo), t.element(find.byKey(const ValueKey('frame')))));
    await t.pump();
    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File(file).writeAsBytes(bytes!.buffer.asUint8List());
    });
  }

  testWidgets('the member\'s thread with the page, whole screen', (t) async {
    await shoot(
        t,
        const ConversationScreen(
          user: {
            'page_peer_id': '6',
            'user_id': '6',
            'user_fullname': 'Test Page',
            'user_picture': 'https://alsrori.com/page-logo.png',
          },
        ),
        '/downloads/thread_member_with_page.png');
    expect(find.text('أهلاً بك، الباقات متاحة على الموقع الآن'), findsOneWidget);
    /* the owner's rule, as a test: the first bubble on screen is the oldest, and the last is the
       newest. Read from the clocks the bubbles draw, not from the order they were handed in. */
    final oldest = t.getCenter(find.textContaining('منذ 5 دقائق')).dy;
    final newest = t.getCenter(find.textContaining('منذ دقيقتين')).dy;
    expect(oldest < newest, isTrue,
        reason: 'the oldest message is at the top and the newest at the bottom');
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(seconds: 2));
  });

  testWidgets('the page\'s own inbox thread in the light', (t) async {
    await shoot(
        t,
        const ConversationScreen(
          conversationId: '58',
          user: {
            'page_id': '6',
            'page_name': 'Test Page',
            'user_id': '227',
            'user_fullname': 'Call Test',
            'user_picture': '',
          },
        ),
        '/downloads/thread_page_side_light.png',
        dark: false);
    expect(find.textContaining('منذ'), findsWidgets,
        reason: 'the times are relative, not a raw timestamp');
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('the page\'s own inbox thread: the page speaks on the right', (t) async {
    await shoot(
        t,
        const ConversationScreen(
          conversationId: '58',
          user: {
            'page_id': '6',
            'page_name': 'Test Page',
            'user_id': '227',
            'user_fullname': 'Call Test',
            'user_picture': '',
          },
        ),
        '/downloads/thread_page_side.png');
    /* both sides of a page's inbox are named: the page by its own name, the member by theirs */
    expect(find.text('Test Page'), findsWidgets, reason: 'the page signs its own words');
    expect(find.text('Call Test'), findsWidgets, reason: 'the member signs theirs');
    final pageText = t.getTopRight(find.text('أهلاً بك، الباقات متاحة على الموقع الآن'));
    final memberText = t.getTopLeft(find.text('استفسار من العضو عن الباقات المتاحة'));
    final oldest = t.getCenter(find.textContaining('منذ 5 دقائق')).dy;
    final newest = t.getCenter(find.textContaining('منذ دقيقتين')).dy;
    expect(oldest < newest, isTrue, reason: 'the oldest message is at the top');
    expect(pageText.dx > 250, isTrue, reason: 'the page is the one speaking: its words sit right');
    expect(memberText.dx < 100, isTrue, reason: 'the member\'s words sit left');
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(seconds: 2));
  });
}
