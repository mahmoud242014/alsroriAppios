import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/screens/feed/funding_screen.dart';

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

  testWidgets('the funding page frame', (t) async {
    t.view.physicalSize = const Size(412 * 3, 892 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);

    fundingRequest = (q) async => {
          'statusCode': 200,
          'body': {
            'status': 'success',
            'data': {
              'requests': [
                {
                  'post_id': 400,
                  'title': 'حملة تمويل تجريبية',
                  'cover': 'https://example.invalid/f.jpg',
                  'amount': 1000,
                  'raised_amount': 250,
                  'total_donations': 4,
                  'author_name': 'Play Review',
                  'time': '2026-12-19 16:11:39',
                }
              ],
              'paging': {'page': 1, 'results': 1, 'has_more': false},
              'words': {
                'title': 'التمويل',
                'description': 'اكتشف طلبات التمويل',
                'raised_of': 'تم جمعها من',
                'no_data': 'لا توجد بيانات للعرض',
                'see_more': 'المزيد من التمويل',
                'donations': 'التبرعات',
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
              child: FundingScreen(
                openCampaign: (_, __) {},
                imageBuilder: (url) => Container(color: const Color(0xFF204020)),
              ),
            ),
          ),
        );
      }),
    ));
    for (var i = 0; i < 40 && find.byKey(const Key('funding_400')).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 30)));
      await t.pump(const Duration(milliseconds: 60));
    }
    expect(find.byKey(const Key('funding_list')), findsOneWidget);
    expect(find.byKey(const Key('funding_amount_400')), findsOneWidget);

    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('/downloads/funding_screen.png').writeAsBytes(bytes!.buffer.asUint8List());
    });
  });
}
