import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/screens/feed/offers_screen.dart';

/// The manage menu on a job or a course row: it is there only when the site says this viewer may
/// manage the post, the edit opens the prefilled form, and the delete is the post delete.
class _Disk extends AssetLoader {
  const _Disk();
  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async =>
      Map<String, dynamic>.from(jsonDecode(
          await File('$path/${locale.languageCode}-${locale.countryCode}.json')
              .readAsString()) as Map);
}

Map<String, dynamic> _row({required bool mine}) => {
      'post_id': '9',
      'manage_post': mine ? 1 : 0,
      'job': {
        'title': 'مهندس شبكات',
        'location': 'القاهرة',
        'type': 'full_time',
        'pay_salary_per': 'per_month',
        'salary_minimum': '9000',
        'salary_maximum': '15000',
        'salary_minimum_currency': {'id': 2, 'code': 'EGP'},
        'description': 'مطلوب مهندس شبكات بخبرة سنتين على الأقل للعمل في القاهرة.',
        'cover_image': 'files/2026/12/cover.jpg',
        'category': 7,
      },
      'photos': const [],
    };

Future<void> _pump(WidgetTester t, {required bool mine}) async {
  offersRequest = (q) async => {
        'statusCode': 200,
        'body': {
          'status': 'success',
          'data': [_row(mine: mine)],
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
          titleKey: 'Jobs',
          subtitleKey: 'Discover the latest jobs',
          filter: 'job',
          categories: OffersScreen.categories,
          sorts: OffersScreen.sorts,
          keyPrefix: 'jobs',
        ),
      );
    }),
  ));
  for (var i = 0; i < 40 && find.byKey(const Key('offer_9')).evaluate().isEmpty; i++) {
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 30)));
    await t.pump(const Duration(milliseconds: 60));
  }
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({'x-lang': 'ar'});
    await EasyLocalization.ensureInitialized();
  });

  testWidgets('a post that is not mine has no menu', (t) async {
    await _pump(t, mine: false);
    expect(find.byKey(const Key('offer_9')), findsOneWidget);
    expect(find.byKey(const Key('jobs_menu_9')), findsNothing);
  });

  testWidgets('my job row carries edit and delete, and delete removes it', (t) async {
    SharedPreferences.setMockInitialValues({});
    final calls = <String>[];
    final client = MockClient((r) async {
      calls.add('${r.method} ${r.url.path} ${r.body}');
      if (r.url.path.contains('feed/modules')) {
        return http.Response(
            jsonEncode({
              'status': 'success',
              'data': {
                'job_categories': [
                  {'id': 7, 'name': 'Engineering'}
                ],
                'currencies': [
                  {'id': 2, 'code': 'EGP'}
                ],
              }
            }),
            200);
      }
      return http.Response(jsonEncode({'status': 'success'}), 200);
    });

    await http.runWithClient(() async {
      await _pump(t, mine: true);
      expect(find.byKey(const Key('jobs_menu_9')), findsOneWidget);

      await t.tap(find.byKey(const Key('jobs_menu_9')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('jobs_edit_9')), findsOneWidget);
      expect(find.byKey(const Key('jobs_delete_9')), findsOneWidget);

      await t.tap(find.byKey(const Key('jobs_delete_9')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('row_delete_yes')));
      await t.pumpAndSettle(const Duration(milliseconds: 100),
          EnginePhase.sendSemanticsUpdate, const Duration(seconds: 5));
    }, () => client);

    expect(calls.any((c) => c.contains('feed/post/delete') && c.contains('"id":"9"')), isTrue,
        reason: 'the delete is the post delete the app already uses');
    expect(find.byKey(const Key('offer_9')), findsNothing, reason: 'the row goes away');
  });

  testWidgets('edit opens the job form prefilled from the row', (t) async {
    SharedPreferences.setMockInitialValues({});
    final client = MockClient((r) async {
      if (r.url.path.contains('feed/modules')) {
        return http.Response(
            jsonEncode({
              'status': 'success',
              'data': {
                'job_categories': [
                  {'id': 7, 'name': 'Engineering'}
                ],
                'currencies': [
                  {'id': 2, 'code': 'EGP'}
                ],
              }
            }),
            200);
      }
      return http.Response(jsonEncode({'status': 'success'}), 200);
    });

    await http.runWithClient(() async {
      await _pump(t, mine: true);
      await t.tap(find.byKey(const Key('jobs_menu_9')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('jobs_edit_9')));
      for (var i = 0; i < 40 && find.byKey(const ValueKey('jw-title')).evaluate().isEmpty; i++) {
        await t.runAsync(() => Future.delayed(const Duration(milliseconds: 30)));
        await t.pump(const Duration(milliseconds: 60));
      }
    }, () => client);

    final title = t.widget<TextField>(find.byKey(const ValueKey('jw-title')));
    expect(title.controller!.text, 'مهندس شبكات');
  });
}
