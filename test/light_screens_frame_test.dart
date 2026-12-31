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

import 'package:alsrori_app/providers/feed_provider.dart';
import 'package:alsrori_app/providers/identity_provider.dart';
import 'package:alsrori_app/providers/system_provider.dart';
import 'package:alsrori_app/providers/user_provider.dart';
import 'package:alsrori_app/screens/chats/chats_screen.dart';
import 'package:alsrori_app/screens/conversation/conversation_screen.dart';
import 'package:alsrori_app/screens/feed/space_screen.dart';
import 'package:alsrori_app/screens/notifications/notifications_screen.dart';
import 'package:alsrori_app/screens/settings/settings_screen.dart';
import 'package:alsrori_app/utilities/chat_identity.dart';
import 'package:alsrori_app/utilities/managed_pages.dart';
import 'package:alsrori_app/widgets/identity_picker.dart';
import 'package:alsrori_app/widgets/profile_avatar.dart';

import 'support/app_fonts.dart';

/// Every main screen in the light build, drawn by the screen itself with the site's own answers
/// handed in through the seams the screens already read. A picture per screen, because "it follows
/// the theme" is a claim and a picture is the proof.
class _Disk extends AssetLoader {
  const _Disk();
  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async =>
      Map<String, dynamic>.from(jsonDecode(
          await File('$path/${locale.languageCode}-${locale.countryCode}.json').readAsString()) as Map);
}

class _SeedUser extends UserNotifier {
  @override
  Map<String, dynamic> build() => {'user_id': '227', 'user_fullname': 'Call Test'};
}

class _FixedIdentity extends IdentityNotifier {
  _FixedIdentity(this.page);
  final ManagedPage? page;
  @override
  ManagedPage? build() => page;
}

const _page = ManagedPage(id: '6', name: 'QA Inbox', picture: '');

String _ago(int minutes) => DateTime.now()
    .toUtc()
    .subtract(Duration(minutes: minutes))
    .toIso8601String()
    .replaceFirst('T', ' ')
    .substring(0, 19);

final Map<String, dynamic> _thread = {
  'conversation_id': 58,
  'messages': <Map<String, dynamic>>[
    {
      'message_id': 391,
      'user_id': 227,
      'page_id': 6,
      'page_name': 'QA Inbox',
      'page_picture': '',
      'message': 'أهلاً بك، الباقات متاحة على الموقع الآن',
      'message_decoded': 'أهلاً بك، الباقات متاحة على الموقع الآن',
      'image': '', 'video': '', 'voice_note': '', 'time': _ago(2), 'is_page': true,
      'reactions': <String, dynamic>{}, 'reactions_total_count': 0,
    },
    {
      'message_id': 390,
      'user_id': 227,
      'page_id': null,
      'page_name': null,
      'page_picture': '',
      'message': 'استفسار من العضو عن الباقات المتاحة',
      'message_decoded': 'استفسار من العضو عن الباقات المتاحة',
      'image': '', 'video': '', 'voice_note': '', 'time': _ago(4), 'is_page': false,
      'reactions': <String, dynamic>{}, 'reactions_total_count': 0,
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
    chatScreenApi = (endpoint, {queryParameters}) async {
      if (endpoint == 'chat/page/thread') {
        return {'statusCode': 200, 'body': {'status': 'success', 'data': _thread}};
      }
      return {'statusCode': 200, 'body': {'status': 'success', 'data': const <String, dynamic>{}}};
    };
    debugSpaceLoader = (ty, id) async => {
          'statusCode': 200,
          'body': {
            'status': 'success',
            'data': {
              'info': {
                'id': 6, 'title': 'QA Inbox', 'description': 'صفحة تجربة لصندوق رسائل الصفحة',
                'picture': '', 'cover': null, 'count': 12, 'likes': 12, 'privacy': 'public',
                'i_am_in': 'off',
              },
              'locked': false, 'posts': const [], 'has_more': false,
            }
          }
        };
    debugSpaceInfoLoader = (ty, id) async => {
          'statusCode': 200,
          'body': {'status': 'success', 'data': {'type': 'page', 'id': 6, 'title': 'QA Inbox', 'can_post': 0}}
        };
  });

  tearDownAll(() {
    profileAvatarImageProvider = null;
    identityAvatarImageProvider = null;
    debugSpaceLoader = null;
    debugSpaceInfoLoader = null;
  });

  Future<void> shoot(WidgetTester t, Widget screen, String file,
      {List<dynamic> extra = const []}) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final overrides = <dynamic>[
        systemProvider.overrideWithValue({
          'system_uploads': 'https://example.invalid/uploads',
          'reactions_enabled': <String, dynamic>{},
          'chat_seen_enabled': '0',
          'voice_notes_chat_enabled': '0',
          'chat_photos_enabled': '0',
          'chat_videos_enabled': '0',
        }),
        userProvider.overrideWith(_SeedUser.new),
        ...extra,
    ];
    await t.pumpWidget(ProviderScope(
      overrides: overrides.cast(),
      child: EasyLocalization(
        supportedLocales: const [Locale('ar', 'SA')],
        path: 'assets/translations',
        assetLoader: const _Disk(),
        fallbackLocale: const Locale('ar', 'SA'),
        startLocale: const Locale('ar', 'SA'),
        child: Builder(
          builder: (context) => MaterialApp(
            debugShowCheckedModeBanner: false,
            /* the light build is the one under test: the theme the person picks when they switch */
            theme: ThemeData(brightness: Brightness.light, fontFamily: 'Tajawal', useMaterial3: true),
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
    for (var i = 0; i < 18; i++) {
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

  testWidgets('the chats list, light', (t) async {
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
    ];
    await shoot(t, ChatsScreen(initialConversations: rows), '/downloads/light_chats_list.png');
    expect(find.text('سارة'), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(seconds: 2));
  });

  testWidgets('a page conversation, light', (t) async {
    await shoot(
        t,
        const ConversationScreen(
          user: {
            'page_peer_id': '6', 'user_id': '6',
            'user_fullname': 'QA Inbox', 'user_picture': '',
          },
        ),
        '/downloads/light_page_thread.png');
    expect(find.text('أهلاً بك، الباقات متاحة على الموقع الآن'), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(seconds: 2));
  });

  testWidgets('the page screen, light', (t) async {
    await shoot(t, const SpaceScreen(type: 'page', id: '6'), '/downloads/light_page_screen.png');
    expect(find.byKey(const Key('space_page_message_6')), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(seconds: 2));
  });

  testWidgets('settings, light', (t) async {
    await shoot(t, const SettingsScreen(), '/downloads/light_settings.png');
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(seconds: 2));
  });

  /* the notifications screen builds its own tab navigator and asks for a Router: it belongs to the
     app shell, not to a screen pumped on its own. Its light picture comes from the shell render. */
  testWidgets('notifications, light', (t) async {
    await shoot(t, const NotificationsScreen(), '/downloads/light_notifications.png', extra: [
      notificationsProvider.overrideWith((ref) async => <dynamic>[
            {
              'notification_id': 1, 'action': 'like', 'time': _ago(5),
              'user_fullname': 'عمر خالد', 'user_name': 'omar', 'user_picture': '',
              'node_url': '', 'message': 'أعجب بمنشورك',
            },
            {
              'notification_id': 2, 'action': 'comment', 'time': _ago(30),
              'user_fullname': 'سارة', 'user_name': 'sara', 'user_picture': '',
              'node_url': '', 'message': 'علّقت على منشورك',
            },
          ]),
    ]);
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(seconds: 2));
  }, skip: 'needs the app Router: the shell render carries this screen');
}
