import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/providers/feed_provider.dart';
import 'package:alsrori_app/providers/user_provider.dart';
import 'package:alsrori_app/utilities/managed_pages.dart';
import 'package:alsrori_app/widgets/post_engagement.dart';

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
  Map<String, dynamic> build() => {
        'user_id': '1',
        'user_fullname': 'Mahmoud Ali',
        'user_picture': '',
      };
}

const _c = {
  'comment_id': '1',
  'author_name': 'Ann',
  'text_plain': 'شكل الصفحة بقى أحسن بكتير',
  'text': 'شكل الصفحة بقى أحسن بكتير',
  'replies': '0',
  'reactions_total_count': '0',
  'author_id': '9',
  'user_id': '9',
  'edit_comment': false,
  'delete_comment': false,
};

/// The comment composer with the identity selector, as the phone draws it: Arabic, dark and light,
/// wide and narrow. The narrow one is the check that a long page name cannot break the row.
void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIconFont();
    SharedPreferences.setMockInitialValues({'x-lang': 'ar'});
    await EasyLocalization.ensureInitialized();
  });

  setUp(() {
    managedPagesRequest = () async => {
          'statusCode': 200,
          'body': {
            'status': 'success',
            'data': [
              {'page_id': '12', 'page_name': 'مطعم القاهرة', 'page_picture': ''},
              {'page_id': '13', 'page_name': 'Alsrori', 'page_picture': ''},
            ]
          }
        };
  });

  Future<void> shot(WidgetTester t, {required double width, required bool dark, required String file, bool pickPage = false}) async {
    t.view.physicalSize = Size(width * 3, 892 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(EasyLocalization(
      supportedLocales: const [Locale('ar', 'SA')],
      path: 'assets/translations',
      assetLoader: const _Disk(),
      fallbackLocale: const Locale('ar', 'SA'),
      startLocale: const Locale('ar', 'SA'),
      child: Builder(builder: (context) {
        return RepaintBoundary(
          key: const ValueKey('frame'),
          child: ProviderScope(
            overrides: [
              userProvider.overrideWith(() => _U()),
              postCommentsProvider.overrideWith((ref, id) async => <dynamic>[_c]),
            ],
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: dark ? ThemeData.dark() : ThemeData.light(),
              locale: context.locale,
              localizationsDelegates: context.localizationDelegates,
              supportedLocales: context.supportedLocales,
              home: Directionality(
                textDirection: ui.TextDirection.rtl,
                child: Builder(
                  builder: (ctx) => Scaffold(
                    body: Center(
                      child: ElevatedButton(
                        onPressed: () => showCommentsSheet(ctx, '27'),
                        child: const Text('open'),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      }),
    ));
    for (var i = 0; i < 40 && find.text('open').evaluate().isEmpty; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 20)));
      await t.pump(const Duration(milliseconds: 40));
    }
    await t.tap(find.text('open'));
    await t.pump();
    for (var i = 0; i < 30 && find.byKey(const ValueKey('comment_identity_bar')).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 20)));
      await t.pump(const Duration(milliseconds: 40));
    }
    await t.pump(const Duration(milliseconds: 300));
    if (pickPage) {
      await t.tap(find.byKey(const ValueKey('comment_identity_bar')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
    }
    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File(file).writeAsBytes(bytes!.buffer.asUint8List());
    });
  }

  testWidgets('composer with the identity bar, Arabic dark 412', (t) async {
    await shot(t, width: 412, dark: true, file: '/downloads/comment_identity_dark_412.png');
  });

  testWidgets('composer with the identity bar, Arabic light 412', (t) async {
    await shot(t, width: 412, dark: false, file: '/downloads/comment_identity_light_412.png');
  });

  testWidgets('composer with the identity bar, Arabic dark 320', (t) async {
    await shot(t, width: 320, dark: true, file: '/downloads/comment_identity_dark_320.png');
  });

  testWidgets('the identity picker open', (t) async {
    await shot(t, width: 412, dark: true, file: '/downloads/comment_identity_picker_412.png', pickPage: true);
  });
}
