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
import 'package:alsrori_app/utilities/profile_about.dart';
import 'package:alsrori_app/providers/system_provider.dart';
import 'package:alsrori_app/providers/user_provider.dart';
import 'package:alsrori_app/screens/feed/profile_screen.dart';
import 'package:alsrori_app/widgets/profile_avatar.dart';

import 'support/app_fonts.dart';

/// The profile in the light build: the name, the handle and the counters, drawn by the screen.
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
    /* the header's counters come from feed/profile/about, not from the profile payload, so the
       render stubs that route too: without it the row draws zeros and shows nothing */
    profileAboutApi = (path, {Map<String, String>? query}) async {
      if (path == 'feed/profile/about') {
        return {
          'statusCode': 200,
          'body': {
            'status': 'success',
            'data': {
              'visible': <String, dynamic>{},
              'about': <String, dynamic>{},
              'counts': {'friends': 12, 'followers': 348, 'following': 96, 'posts': 41},
              'friends': <dynamic>[],
            },
          },
        };
      }
      return {
        'statusCode': 200,
        'body': {'status': 'success', 'data': {'friends': <dynamic>[], 'has_more': false}},
      };
    };
  });

  tearDownAll(() {
    profileAvatarImageProvider = null;
    profileAboutApi = (path, {Map<String, String>? query}) async =>
        {'statusCode': 0, 'body': null};
  });

  testWidgets('the profile, light', (t) async {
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
        profileProvider.overrideWith((ref, u) async => {
              'profile': {
                'user_id': 9,
                'user_name': 'omar.k',
                'user_fullname': 'عمر خالد',
                /* the header draws the cover and the avatar through its own decoration, which has
                   no test seam: empty here keeps the render off the network */
                'user_picture': '',
                'user_cover': '',
                'user_verified': true,
                'user_biography': 'مصمم ومحب للتصوير',
                'friends_count': 12,
                'followers_count': 348,
                'following_count': 96,
                'friendship': 'add',
                'following': 'follow',
                'is_me': false,
              },
              'posts': [],
              'has_more': false,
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
            theme: ThemeData(brightness: Brightness.light, fontFamily: 'Tajawal', useMaterial3: true),
            locale: context.locale,
            localizationsDelegates: context.localizationDelegates,
            supportedLocales: context.supportedLocales,
            home: const Directionality(
              textDirection: ui.TextDirection.rtl,
              child: RepaintBoundary(
                key: ValueKey('frame'),
                child: ProfileScreen(username: 'omar.k'),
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
      await File('/downloads/light_profile.png').writeAsBytes(bytes!.buffer.asUint8List());
    });
    expect(find.text('عمر خالد'), findsWidgets);
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(seconds: 2));
  });
}
