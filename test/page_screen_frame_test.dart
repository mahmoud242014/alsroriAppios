import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/common/themes.dart';
import 'package:alsrori_app/providers/user_provider.dart';
import 'package:alsrori_app/screens/feed/space_screen.dart';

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
  Map<String, dynamic> build() => {'user_id': '1', 'user_fullname': 'Mahmoud Ali', 'user_picture': ''};
}

Map<String, dynamic> _post(String id, String text) => {
      'post_id': id,
      'user_id': '1',
      'user_name': 'mahmoud',
      'user_fullname': 'Mahmoud Ali',
      'user_picture': '',
      'user_verified': '1',
      'text': text,
      'text_plain': text,
      'time': '2026-12-30 09:00:00',
      'comments': '2',
      'likes': '5',
      'shares': '1',
      'reactions_total_count': '5',
      'photo': '',
      'is_page': '1',
      'page_id': '1',
      'page_name': 'مطعم القاهرة',
    };

/// The page screen as the phone draws it, dark and light: the unit the owner said looked like a
/// file rather than a page.
void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({'x-lang': 'ar'});
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadAppFonts();
    await loadIconFont();
    await EasyLocalization.ensureInitialized();
    /* the page's picture goes through the image cache, which asks for a temp directory */
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync().path,
    );
  });

  tearDown(() => debugSpaceLoader = null);

  Future<void> shot(WidgetTester t, {required bool dark, required String file}) async {
    t.view.physicalSize = const Size(412 * 2, 900 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    debugSpaceLoader = (type, id) async => {
          'statusCode': 200,
          'body': {
            'status': 'success',
            'data': {
              'info': {
                'title': 'مطعم القاهرة',
                'name': 'مطعم القاهرة',
                'picture': '',
                'cover': '',
                'category_name': 'مطاعم',
                'company': 'القاهرة للأغذية',
                'location': 'مدينة نصر',
                'country_name': 'مصر',
                'language_name': 'العربية',
                'website': 'cairo-bites.com',
                'phone': '01000000000',
                'likes': 1240,
                'verified': 1,
                'created': '2024-05-01',
                'unread_notifications': 2,
                'i_admin': true,
              },
              'posts': [_post('1', 'عرض النهاردة: فطار شرقي كامل'), _post('2', 'الفرع الجديد فتح')],
              'has_more': false,
              'is_admin': true,
              'pending': 0,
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
                child: SpaceScreen(type: 'page', id: '1'),
              ),
            ),
          ),
        );
      }),
    ));
    for (var i = 0; i < 40 && find.textContaining('مطعم القاهرة').evaluate().isEmpty; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 30)));
      await t.pump(const Duration(milliseconds: 60));
    }
    await t.pump(const Duration(milliseconds: 400));
    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File(file).writeAsBytes(bytes!.buffer.asUint8List());
    });
  }

  testWidgets('the page screen, dark', (t) async {
    await shot(t, dark: true, file: '/downloads/page_screen_dark.png');
  });

  testWidgets('the page screen, light', (t) async {
    await shot(t, dark: false, file: '/downloads/page_screen_light.png');
  });
}
