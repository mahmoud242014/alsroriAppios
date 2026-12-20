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

/// Live shape with local fixture artwork: the CDN itself is not part of this widget test.
Map<String, dynamic> live() => Map<String, dynamic>.from(jsonDecode(
    File('test/fixtures/list_pages/memories.json').readAsStringSync())['body'] as Map);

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

    final images = <String>{};
    final opened = <String>[];
    final data = live()['data'] as Map;
    final rows = (data['items'] as List).cast<Map>();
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
                userId: '1000',
                onOpenPost: opened.add,
                imageBuilder: (url) {
                  images.add(url);
                  return DecoratedBox(
                    decoration: const BoxDecoration(gradient: LinearGradient(
                      begin: Alignment.topLeft, end: Alignment.bottomRight,
                      colors: [Color(0xFF174766), Color(0xFF6D6BAD), Color(0xFF0E2432)],
                    )),
                    child: const Align(alignment: Alignment.topCenter, child: Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: Text('FIXTURE', style: TextStyle(fontSize: 10, color: Colors.white)),
                    )),
                  );
                },
              ),
            ),
          ),
        );
      }),
    ));
    final video = rows.firstWhere((row) => row['type'] == 'video');
    final videoTile = find.byKey(Key('memory_video_${video['id']}'));
    for (var i = 0; i < 60 && videoTile.evaluate().isEmpty; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 30)));
      await t.pump(const Duration(milliseconds: 60));
    }
    expect(videoTile, findsOneWidget);
    expect(find.text('ذكريات'), findsOneWidget);
    expect(find.byKey(const Key('memories_count')), findsOneWidget);
    for (final row in rows) {
      final poster = '${row['thumbnail'] ?? ''}';
      final url = poster.isNotEmpty ? poster : '${row['media']}';
      expect(images, contains(url));
      expect(find.byKey(Key('memory_label_${row['id']}')), findsOneWidget);
    }
    await t.tap(videoTile);
    expect(opened, ['${video['post_id']}']);
    await t.pump(const Duration(milliseconds: 300));

    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('/downloads/profile_memories.png').writeAsBytes(bytes!.buffer.asUint8List());
    });
    await t.pump(const Duration(seconds: 1));
  });
}
