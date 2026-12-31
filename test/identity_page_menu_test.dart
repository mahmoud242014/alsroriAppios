import 'dart:io';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/common/themes.dart';
import 'package:alsrori_app/providers/identity_provider.dart';
import 'package:alsrori_app/providers/user_provider.dart';
import 'package:alsrori_app/utilities/managed_pages.dart';
import 'package:alsrori_app/widgets/app_menu_drawer.dart';

import 'support/app_fonts.dart';

/// Speaking as a page is visible and reversible: the menu draws the page, says so, and one tap puts
/// the person back.
void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIconFont();
  });

  testWidgets('the menu shows the page, says it, and takes one tap to go back', (t) async {
    SharedPreferences.setMockInitialValues({});
    t.view.physicalSize = const Size(1170, 2532);
    t.view.devicePixelRatio = 3.0;
    addTearDown(t.view.reset);

    const page = ManagedPage(id: '41', name: 'Alsrori', picture: '');
    await t.pumpWidget(ProviderScope(
      overrides: [
        userProvider.overrideWith(_Seed.new),
        activeIdentityProvider.overrideWith(_Page.new),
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
              debugShowCheckedModeBanner: false,
              theme: appTheme(context: context, isDark: true),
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

    /* the card is the page's, not the person's */
    expect(find.text(page.name), findsWidgets);
    expect(find.byKey(const ValueKey('identity_page_strip')), findsOneWidget);
    expect(find.text('بتتكلم باسم Alsrori'), findsOneWidget);

    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('/downloads/menu_speaking_as_page.png').writeAsBytes(bytes!.buffer.asUint8List());
    });

    await t.tap(find.byKey(const ValueKey('identity_back_to_me')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('identity_page_strip')), findsNothing);
    expect(find.text('محمود علي'), findsWidgets, reason: 'the person is back');
  });
}

class _Seed extends UserNotifier {
  @override
  Map<String, dynamic> build() => {
        'user_id': 7,
        'name': 'محمود علي',
        'user_name': 'mahmoud',
        'picture': '',
        'verified': true,
      };
}

class _Page extends IdentityNotifier {
  @override
  ManagedPage? build() => const ManagedPage(id: '41', name: 'Alsrori', picture: '');
}
