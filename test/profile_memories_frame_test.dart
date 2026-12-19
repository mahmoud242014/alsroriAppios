import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/screens/feed/profile_memories.dart';

import 'support/app_fonts.dart';

class _Disk extends AssetLoader {
  const _Disk();
  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async =>
      Map<String, dynamic>.from(jsonDecode(
          await File('$path/${locale.languageCode}-${locale.countryCode}.json')
              .readAsString()) as Map);
}

/// The five items the live route answered for 194, exactly as it answered them.
Map<String, dynamic> live() => Map<String, dynamic>.from(jsonDecode(
    File('/downloads/memories_live.json').readAsStringSync()) as Map);

void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIconFont();
    SharedPreferences.setMockInitialValues({'x-lang': 'ar'});
    await EasyLocalization.ensureInitialized();
  });

  testWidgets('the memories grid, from the live answer', (t) async {
    t.view.physicalSize = const Size(412 * 3, 892 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);

    memoriesRequest = (q) async => {'statusCode': 200, 'body': live()};

    await t.pumpWidget(EasyLocalization(
      supportedLocales: const [Locale('ar', 'SA')],
      path: 'assets/translations',
      assetLoader: const _Disk(),
      fallbackLocale: const Locale('ar', 'SA'),
      startLocale: const Locale('ar', 'SA'),
      child: Builder(builder: (context) {
        return RepaintBoundary(
          key: const ValueKey('frame'),
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: ThemeData.light(),
            locale: context.locale,
            localizationsDelegates: context.localizationDelegates,
            supportedLocales: context.supportedLocales,
            home: Directionality(
              textDirection: ui.TextDirection.rtl,
              child: ProfileMemoriesScreen(
                userId: '194',
                onOpenPost: (_) {},
                /* the site's own pictures do not load in a test; the layout is what is drawn */
                imageBuilder: (url) => Container(
                  color: url.contains('video') ? const Color(0xFF3A3A6A) : const Color(0xFF204020),
                ),
              ),
            ),
          ),
        );
      }),
    ));
    for (var i = 0; i < 60 && find.byKey(const Key('memory_photo_28')).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 30)));
      await t.pump(const Duration(milliseconds: 60));
    }
    expect(find.byKey(const Key('memory_photo_28')), findsOneWidget);
    expect(find.byKey(const Key('memory_video_24')), findsOneWidget);
    expect(find.byKey(const Key('memory_reel_21')), findsOneWidget);
    expect(find.text('ذكريات'), findsOneWidget);

    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('/downloads/profile_memories.png').writeAsBytes(bytes!.buffer.asUint8List());
    });
    await t.pump(const Duration(seconds: 1));
  });
}
