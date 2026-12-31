import 'dart:io';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/common/themes.dart';
import 'package:alsrori_app/providers/user_provider.dart';
import 'package:alsrori_app/utilities/managed_pages.dart';
import 'package:alsrori_app/utilities/page_unread.dart';
import 'package:alsrori_app/widgets/app_menu_drawer.dart';

import 'support/app_fonts.dart';

/// The menu, as the site's drawer draws it, at phone width and in Arabic.
void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIconFont();
  });

  testWidgets('the menu with a page unread badge and its pages switcher', (t) async {
    pageUnreadRequest = () async => {
          'statusCode': 200,
          'body': {
            'status': 'success',
            'page_unread': [
              {'page_id': '12', 'page_name': 'مطعم القاهرة', 'page_picture': '', 'unread': 3},
            ],
            'page_unread_total': 3,
          }
        };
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
    t.view.physicalSize = const Size(1170, 2532);
    t.view.devicePixelRatio = 3.0;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
      overrides: [userProvider.overrideWith(() => _Seed())],
      child: EasyLocalization(
        supportedLocales: const [Locale('ar', 'SA')],
        path: 'assets/translations',
        fallbackLocale: const Locale('ar', 'SA'),
        startLocale: const Locale('ar', 'SA'),
        child: Builder(builder: (context) {
          return RepaintBoundary(
            key: const ValueKey('frame'),
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: appTheme(context: context, isDark: false),
              locale: const Locale('ar', 'SA'),
              localizationsDelegates: context.localizationDelegates,
              supportedLocales: context.supportedLocales,
              home: Directionality(
                textDirection: ui.TextDirection.rtl,
                child: Builder(builder: (inner) {
                  return Scaffold(
                    backgroundColor: Theme.of(context).colorScheme.surface,
                    body: Center(
                      child: ElevatedButton(
                        onPressed: () => showAppMenu(inner),
                        child: const Text('menu'),
                      ),
                    ),
                  );
                }),
              ),
            ),
          );
        }),
      ),
    ));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 80));
    }
    await t.tap(find.text('menu'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));

    expect(find.byKey(const ValueKey('app_menu_badge_my_pages_row')), findsOneWidget);

    Future<void> shot(String file) async {
      final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
      await t.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 2.0);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        await File(file).writeAsBytes(bytes!.buffer.asUint8List());
      });
    }

    /* the drawer on its own, before any sheet is opened: the frame that shows what the panel
       itself looks like. The sheet's own barrier dims everything under it, so the later shot is
       the sheet's evidence, not the panel's. */
    await shot('/downloads/menu_pages_badge.png');
    await shot('/downloads/menu_light_drawer.png');

    await t.tap(find.byKey(const ValueKey('app_menu_row_page_switcher_row')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    expect(find.byKey(const ValueKey('menu_page_12')), findsOneWidget);
    await shot('/downloads/menu_pages_light.png');
  });
}

class _Seed extends UserNotifier {
  @override
  Map<String, dynamic> build() => {
        'name': 'محمود علي',
        'user_name': 'mahmoud',
        'verified': 1,
      };
}
