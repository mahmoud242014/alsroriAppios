import 'dart:io';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/providers/user_provider.dart';
import 'package:alsrori_app/widgets/app_menu_drawer.dart';

import 'support/app_fonts.dart';

/// The menu, as the site's drawer draws it, at phone width and in Arabic.
void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIconFont();
  });

  testWidgets('the menu carries the site rows and leaves out what the app has no screen for', (t) async {
    t.view.physicalSize = const Size(1170, 2532);
    t.view.devicePixelRatio = 3.0;
    addTearDown(t.view.reset);

    await t.pumpWidget(ProviderScope(
      overrides: [
        userProvider.overrideWith(() => _Seed()),
      ],
      child: EasyLocalization(
        supportedLocales: const [Locale('ar', 'SA')],
        path: 'assets/translations',
        fallbackLocale: const Locale('ar', 'SA'),
        startLocale: const Locale('ar', 'SA'),
        child: Builder(builder: (context) {
          return RepaintBoundary(
            key: const ValueKey('frame'),
            child: MaterialApp(
            theme: ThemeData.dark(),
            locale: const Locale('ar', 'SA'),
            localizationsDelegates: context.localizationDelegates,
            supportedLocales: context.supportedLocales,
            home: Directionality(
              textDirection: ui.TextDirection.rtl,
              child: Builder(builder: (inner) {
                return Scaffold(
                  backgroundColor: const Color(0xFF18191A),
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
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }
    await t.tap(find.text('menu'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));

    expect(find.byKey(const ValueKey('app_menu_panel')), findsOneWidget);
    expect(find.byKey(const ValueKey('app_menu_switch_account')), findsOneWidget);
    expect(find.byKey(const ValueKey('app_menu_profile')), findsOneWidget);
    expect(find.byKey(const ValueKey('app_menu_shortcut_saved')), findsOneWidget);
    expect(find.byKey(const ValueKey('app_menu_row_friends')), findsOneWidget);
    expect(find.byKey(const ValueKey('app_menu_more')), findsOneWidget);
    /* the developer row sits just above sign out, which pushes sign out past the fold on a 390
       screen: it is still in the menu, and the test looks at the built list rather than the viewport */
    expect(find.byKey(const ValueKey('app_menu_row_sign_out_row'), skipOffstage: false), findsOneWidget);
    expect(find.byKey(const ValueKey('app_menu_row_developer'), skipOffstage: false), findsOneWidget);
    /* groups and games both have destinations now, and the row I misread is still absent */
    /* Groups is a shortcut now, not a row: the row was the same destination twice */
    expect(find.byKey(const ValueKey('app_menu_shortcut_groups')), findsOneWidget);
    expect(find.byKey(const ValueKey('app_menu_shortcut_groups')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('app_menu_more')));
    await t.pump(const Duration(milliseconds: 200));
    /* the games row sits far down the list, so the drawer has to be scrolled to it */
    await t.scrollUntilVisible(
        find.byKey(const ValueKey('app_menu_row_games')), 160,
        scrollable: find.byType(Scrollable).last);
    expect(find.byKey(const ValueKey('app_menu_row_games')), findsOneWidget);
    expect(find.text('الألعاب'), findsOneWidget);
    /* forums has its own screen and a row of its own: it was lost when the dead tabs went, and the
       drawer test never asserted it, which is how it stayed missing */
    await t.scrollUntilVisible(
        find.byKey(const ValueKey('app_menu_row_forums')), 160,
        scrollable: find.byType(Scrollable).last);
    expect(find.byKey(const ValueKey('app_menu_row_forums')), findsOneWidget);
    expect(find.text('المنتديات'), findsOneWidget);
    expect(find.text('ترتيبات'), findsNothing);

    /* the frame of the open menu */
    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('/downloads/app_menu.png').writeAsBytes(bytes!.buffer.asUint8List());
    });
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
