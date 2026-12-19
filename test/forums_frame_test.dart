import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/screens/feed/forums_screen.dart';

import 'support/app_fonts.dart';

class _Disk extends AssetLoader {
  const _Disk();
  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async =>
      Map<String, dynamic>.from(jsonDecode(
          await File('$path/${locale.languageCode}-${locale.countryCode}.json')
              .readAsString()) as Map);
}

void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIconFont();
    SharedPreferences.setMockInitialValues({'x-lang': 'ar'});
    await EasyLocalization.ensureInitialized();
  });

  testWidgets('the forums page frame', (t) async {
    t.view.physicalSize = const Size(412 * 3, 892 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);

    /* the words are the live answer's own (`forums/list` as 194); the boards are a fixture
       because the site has none yet */
    debugForumsApi = (endpoint, query) async => {
          'statusCode': 200,
          'body': {
            'status': 'success',
            'data': {
              'boards': [
                {
                  'forum_id': 11,
                  'name': 'قسم تجريبي',
                  'description': 'قسم لعرض شكل القائمة',
                  'threads': 3,
                  'replies': 12,
                  'childs': [
                    {'forum_id': 12, 'name': 'قسم فرعي', 'threads': 1, 'replies': 2, 'childs': []}
                  ],
                }
              ],
              'words': {
                'title': 'المنتديات',
                'threads': 'المواضيع',
                'replies': 'الردود',
                'no_data': 'لا توجد بيانات للعرض',
              },
            }
          }
        };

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
              child: Scaffold(
                appBar: AppBar(title: const Text('المنتديات')),
                body: const ForumsTab(),
              ),
            ),
          ),
        );
      }),
    ));
    for (var i = 0; i < 40 && find.text('قسم تجريبي').evaluate().isEmpty; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 30)));
      await t.pump(const Duration(milliseconds: 60));
    }
    expect(find.text('قسم تجريبي'), findsOneWidget);
    expect(find.textContaining('المواضيع'), findsWidgets);

    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('/downloads/forums_screen.png').writeAsBytes(bytes!.buffer.asUint8List());
    });
  });
}
