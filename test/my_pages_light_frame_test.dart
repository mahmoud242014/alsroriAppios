import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/screens/feed/my_pages_screen.dart';
import 'package:alsrori_app/utilities/page_unread.dart';

import 'support/app_fonts.dart';

/// The pages this account manages, in the light build and in Arabic: the rows the site's own
/// pages list draws, with the unread badge and the counters.
class _Disk extends AssetLoader {
  const _Disk();
  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async =>
      Map<String, dynamic>.from(jsonDecode(
          await File('$path/${locale.languageCode}-${locale.countryCode}.json').readAsString()) as Map);
}

void main() {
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
  });

  testWidgets('the managed pages, light', (t) async {
    myPagesRequest = (path, {Map<String, String>? queryParameters}) async => {
          'statusCode': 200,
          'body': {
            'status': 'success',
            'data': [
              {
                'page_id': '6',
                'page_name': 'QA Inbox',
                'page_title': 'QA Inbox',
                'page_category': '11',
                'category_name': 'أعمال',
                'page_picture': '',
                'likes': 1240,
              },
              {
                'page_id': '12',
                'page_name': 'مطعم القاهرة',
                'page_title': 'مطعم القاهرة',
                'page_category': '3',
                'category_name': 'مطاعم',
                'page_picture': '',
                'likes': 87,
              },
            ],
          }
        };
    pageUnreadRequest = () async => {
          'statusCode': 200,
          'body': {
            'status': 'success',
            'page_unread': [
              {'page_id': '6', 'page_name': 'QA Inbox', 'page_picture': '', 'unread': 3},
            ],
            'page_unread_total': 3,
          }
        };

    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);

    await t.pumpWidget(EasyLocalization(
      supportedLocales: const [Locale('ar', 'SA')],
      path: 'assets/translations',
      assetLoader: const _Disk(),
      fallbackLocale: const Locale('ar', 'SA'),
      startLocale: const Locale('ar', 'SA'),
      child: Builder(
        builder: (context) => MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(brightness: Brightness.light, useMaterial3: true, fontFamily: 'Tajawal'),
          locale: context.locale,
          localizationsDelegates: context.localizationDelegates,
          supportedLocales: context.supportedLocales,
          home: const Directionality(
            textDirection: ui.TextDirection.rtl,
            child: RepaintBoundary(key: ValueKey('frame'), child: MyPagesScreen()),
          ),
        ),
      ),
    ));
    for (var i = 0; i < 12; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump(const Duration(milliseconds: 40));
    }
    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('/downloads/pages_light_ar.png').writeAsBytes(bytes!.buffer.asUint8List());
    });
    expect(find.text('QA Inbox'), findsWidgets);
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(seconds: 2));
  });
}
