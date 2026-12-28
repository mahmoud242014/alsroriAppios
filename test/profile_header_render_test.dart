import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:alsrori_app/widgets/profile_header.dart';

import 'support/app_fonts.dart';
import 'support/material_font.dart';

class _Disk extends AssetLoader {
  const _Disk();
  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async {
    final code = (locale.countryCode == null || locale.countryCode!.isEmpty)
        ? locale.languageCode
        : '${locale.languageCode}-${locale.countryCode}';
    return Map<String, dynamic>.from(
        jsonDecode(await File('$path/$code.json').readAsString()) as Map);
  }
}

/// The profile header as a phone draws it at 360dp, with both marks and a real name: the three
/// things his 11/12 voice note asked about — the name and the handle not crammed together, both
/// badges beside the name, and an action row that does not run off the screen.
void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIconFont();
    SharedPreferences.setMockInitialValues({'x-lang': 'ar'});
    await EasyLocalization.ensureInitialized();
  });

  testWidgets('the profile header at 360dp', (tester) async {
    debugDisableShadows = false;
    tester.view.physicalSize = const Size(360 * 2, 760 * 2);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(EasyLocalization(
      supportedLocales: const [Locale('ar', 'SA'), Locale('en', 'US')],
      path: 'assets/translations',
      assetLoader: const _Disk(),
      fallbackLocale: const Locale('ar', 'SA'),
      startLocale: const Locale('ar', 'SA'),
      child: Builder(builder: (context) => MaterialApp(
        locale: context.locale,
        supportedLocales: context.supportedLocales,
        localizationsDelegates: context.localizationDelegates,
        debugShowCheckedModeBanner: false,
        home: Directionality(
          textDirection: ui.TextDirection.rtl,
          child: Scaffold(
            backgroundColor: Colors.white,
            body: SingleChildScrollView(
              child: RepaintBoundary(
                key: const ValueKey('frame'),
                child: ProfileHeader(
                  cover: '',
                  avatar: '',
                  name: 'Mahmoud Ali',
                  handle: '@mahmoud',
                  verified: true,
                  family: true,
                  bio: 'من القاهرة. بكتب عن السفر والتصوير.',
                  details: const [
                    ProfileHeaderDetail(Icons.work_outline, 'Alsrori'),
                    ProfileHeaderDetail(Icons.place_outlined, 'Cairo, Egypt'),
                  ],
                  friends: 12,
                  followers: 340,
                  following: 180,
                  posts: 21,
                  primaryLabel: 'متابعة',
                  onPrimary: () {},
                  onSecondary: () {},
                  onCoverTap: () {},
                  onAvatarTap: () {},
                ),
              ),
            ),
          ),
        ),
      )),
    ));
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump(const Duration(milliseconds: 40));
    }

    final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('/downloads/profile_header_now.png').writeAsBytes(bytes!.buffer.asUint8List());
    });
    debugDisableShadows = true;
  });
}
