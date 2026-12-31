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
import 'package:alsrori_app/screens/feed/space_screen.dart';
import 'package:alsrori_app/widgets/identity_picker.dart';
import 'package:alsrori_app/widgets/profile_avatar.dart';

import 'support/app_fonts.dart';

/// The page's own screen, as page 6 answered it: the like control and the «رسالة» button that opens
/// the member's thread with the page.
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
    /* page 6's own fields, from GET feed/space/info and feed/space for the page */
    debugSpaceLoader = (ty, id) async => {
          'statusCode': 200,
          'body': {
            'status': 'success',
            'data': {
              'info': {
                'id': 6,
                'title': 'QA Inbox',
                'description': 'صفحة تجربة لصندوق رسائل الصفحة',
                /* the header draws its picture through its own decoration, which has no test seam:
                   empty here keeps the render off the network, and a real device shows the logo */
                'picture': '',
                'cover': null,
                'count': 12,
                'likes': 12,
                'privacy': 'public',
                'i_am_in': 'off',
              },
              'locked': false,
              'posts': const [],
              'has_more': false,
            }
          }
        };
    debugSpaceInfoLoader = (ty, id) async => {
          'statusCode': 200,
          'body': {
            'status': 'success',
            'data': {'type': 'page', 'id': 6, 'title': 'QA Inbox', 'can_post': 0, 'i_admin': 0, 'i_member': 0}
          }
        };
  });

  tearDownAll(() {
    debugSpaceLoader = null;
    debugSpaceInfoLoader = null;
    profileAvatarImageProvider = null;
    identityAvatarImageProvider = null;
  });

  testWidgets('a page screen offers like and message', (t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);

    await t.pumpWidget(ProviderScope(
      overrides: [
        systemProvider.overrideWithValue({
          'system_uploads': 'https://example.invalid/uploads',
          'reactions_enabled': <String, dynamic>{},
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
            theme: ThemeData(brightness: Brightness.dark, fontFamily: 'Tajawal', useMaterial3: true),
            locale: context.locale,
            localizationsDelegates: context.localizationDelegates,
            supportedLocales: context.supportedLocales,
            home: const Directionality(
              textDirection: ui.TextDirection.rtl,
              child: RepaintBoundary(
                key: ValueKey('frame'),
                child: SpaceScreen(type: 'page', id: '6'),
              ),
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
      await File('/downloads/page_screen_message_button.png').writeAsBytes(bytes!.buffer.asUint8List());
    });

    expect(find.byKey(const Key('space_page_message_6')), findsOneWidget);
    final messageButton = t.widget<OutlinedButton>(find.byKey(const Key('space_page_message_6')));
    expect(messageButton.onPressed, isNotNull, reason: 'the button opens the thread, it is not disabled');
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(seconds: 2));
  });
}
