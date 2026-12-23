import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/screens/feed/offers_screen.dart';
import 'package:alsrori_app/screens/feed/post_detail_screen.dart';

/// A row in the jobs or courses list opens its own post. It used to push the offers tab for every
/// listing, so tapping a job showed offers instead of the job.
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
    SharedPreferences.setMockInitialValues({'x-lang': 'ar'});
    await EasyLocalization.ensureInitialized();
  });

  for (final listing in [
    ('job', 'jobs', 'Jobs'),
    ('course', 'courses', 'Courses'),
  ]) {
    testWidgets('a ${listing.$1} row opens that ${listing.$1}, not the offers tab',
        (t) async {
      t.view.physicalSize = const Size(1080, 2400);
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);

      offersRequest = (q) async => {
            'statusCode': 200,
            'body': {
              'status': 'success',
              'data': [
                {
                  'post_id': '77',
                  'job': {'title': 'مهندس شبكات', 'location': 'القاهرة'},
                  'course': {'title': 'دورة شبكات', 'location': 'أونلاين'},
                  'photos': const [],
                }
              ],
              'has_more': false,
            }
          };

      await t.pumpWidget(EasyLocalization(
        supportedLocales: const [Locale('ar', 'SA')],
        path: 'assets/translations',
        assetLoader: const _Disk(),
        fallbackLocale: const Locale('ar', 'SA'),
        startLocale: const Locale('ar', 'SA'),
        child: Builder(builder: (context) {
          return MaterialApp(
            locale: context.locale,
            localizationsDelegates: context.localizationDelegates,
            supportedLocales: context.supportedLocales,
            home: SectionListScreen(
              titleKey: listing.$3,
              subtitleKey: 'Discover the latest',
              filter: listing.$1,
              categories: OffersScreen.categories,
              sorts: OffersScreen.sorts,
              keyPrefix: listing.$2,
            ),
          );
        }),
      ));

      for (var i = 0; i < 40 && find.byKey(const Key('offer_77')).evaluate().isEmpty; i++) {
        await t.runAsync(() => Future.delayed(const Duration(milliseconds: 30)));
        await t.pump(const Duration(milliseconds: 60));
      }
      expect(find.byKey(const Key('offer_77')), findsOneWidget);

      await t.tap(find.byKey(const Key('offer_77')));
      await t.pump(const Duration(milliseconds: 100));
      await t.pump(const Duration(milliseconds: 100));

      expect(find.byType(PostDetailScreen), findsOneWidget,
          reason: 'the row must open its own post, not another listing');
    });
  }
}
