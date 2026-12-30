import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/common/themes.dart';
import 'package:alsrori_app/providers/user_provider.dart';
import 'package:alsrori_app/screens/feed/group_pending_screen.dart';
import 'package:alsrori_app/screens/feed/space_screen.dart' show debugGroupReader;

import 'support/app_fonts.dart';

class _Disk extends AssetLoader {
  const _Disk();
  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async =>
      Map<String, dynamic>.from(jsonDecode(
          await File('$path/${locale.languageCode}-${locale.countryCode}.json')
              .readAsString()) as Map);
}

class _U extends UserNotifier {
  @override
  Map<String, dynamic> build() => {
        'user_id': '228',
        'user_fullname': 'Call Test',
        'user_name': 'calltest_b',
        'user_picture': '',
      };
}

/// One transparent pixel: the profile's image seam draws it instead of fetching a picture.
final Uint8List _px = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGO4dO3RfwAIkgOKwPt9egAAAABJRU5ErkJggg==');

/// The site's own profile answer, read live on 30 Dec for @mahmoudali: the profile row plus
/// three posts with their media stripped, because a render has no image cache.
const String _profileBody = r'''
{"status": "success", "data": {"profile": {"user_id": 1, "user_name": "mahmoudali", "user_firstname": "Mahmoud", "user_lastname": "Ali", "user_fullname": "Mahmoud Ali", "user_picture": "https://pub-f9bde456413e4ec4b6452a31dbb0f952.r2.dev/uploads/photos/2026/12/alsrori_22a4e260f9607c9eb390483234648625.jpg", "user_cover": "https://pub-f9bde456413e4ec4b6452a31dbb0f952.r2.dev/uploads/photos/2026/12/alsrori_25fae4446180544b7f76c24d2845d2c9_cropped.png", "user_verified": true, "user_family_verified": 0, "user_gender": "1", "user_biography": "I&#039;m Mahmoud Ali, the CEO and lead developer at THE MA Designs. With over 10 years of experience in web development, I specialize in creating innovative digital solutions that drive business growth.\r\n\r\nMy expertise spans both frontend and backend technologies, allowing me to deliver complete, end-to-end solutions tailored to your specific needs.", "user_note": "", "user_subscribed": true, "friends_count": "13", "mutual_friends_count": 0, "i_follow": false, "is_friend": false, "is_me": false, "friendship": "add", "following": "follow"}, "posts": [], "has_more": false}}
''';

String _bodyFor(Uri url) {
  final p = url.path;
  if (p.contains('feed/profile')) return _profileBody;
  return jsonEncode({'status': 'success', 'data': []});
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({'x-lang': 'ar'});
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadAppFonts();
    await loadIconFont();
    await EasyLocalization.ensureInitialized();
  });

  tearDown(() => debugGroupReader = null);

  Future<void> shot(WidgetTester t, {required bool dark, required String file}) async {
    /* the site's own queue answer: two posts waiting for the group's approval */
    debugGroupReader = (path, query) async => {
          'statusCode': 200,
          'body': {
            'status': 'success',
            'data': {
              'posts': [
                {
                  'post_id': '901',
                  'post_author_name': 'Call Test',
                  'text_plain': 'منشور مستني موافقة الأدمن على الجروب',
                },
                {
                  'post_id': '902',
                  'post_author_name': 'Sara Ahmed',
                  'text_plain': 'Another post waiting for approval, with a longer line of text so the card wraps twice.',
                },
              ],
            },
          },
        };
    t.view.physicalSize = const Size(412 * 2, 900 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(EasyLocalization(
      supportedLocales: const [Locale('ar', 'SA')],
      path: 'assets/translations',
      assetLoader: const _Disk(),
      fallbackLocale: const Locale('ar', 'SA'),
      startLocale: const Locale('ar', 'SA'),
      child: Builder(builder: (context) {
        return ProviderScope(
          overrides: [userProvider.overrideWith(() => _U())],
          child: RepaintBoundary(
            key: const ValueKey('frame'),
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: appTheme(context: context, isDark: dark),
              locale: const Locale('ar', 'SA'),
              localizationsDelegates: context.localizationDelegates,
              supportedLocales: context.supportedLocales,
              home: const Directionality(
                textDirection: ui.TextDirection.rtl,
                child: GroupPendingScreen(groupId: '1'),
              ),
            ),
          ),
        );
      }),
    ));
    for (var i = 0; i < 30; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await t.pump(const Duration(milliseconds: 60));
    }
    await t.pump(const Duration(milliseconds: 300));
    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File(file).writeAsBytes(bytes!.buffer.asUint8List());
    });
  }

  testWidgets('group pending queue, dark', (t) async {
    await shot(t, dark: true, file: '/downloads/group_pending_dark.png');
  });

  testWidgets('group pending queue, light', (t) async {
    await shot(t, dark: false, file: '/downloads/group_pending_light.png');
  });
}
