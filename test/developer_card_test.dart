import 'dart:io';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/providers/user_provider.dart';
import 'package:alsrori_app/utilities/external_link.dart';
import 'package:alsrori_app/widgets/app_menu_drawer.dart';
import 'package:alsrori_app/widgets/developer_card.dart';

import 'support/app_fonts.dart';

/// The developer entry: his photo in the account menu, a card with his name, and one tap to his
/// Instagram in the browser.
void main() {
  late List<Uri> launched;

  setUpAll(() async {
    await loadAppFonts();
    await loadIconFont();
  });

  setUp(() {
    launched = [];
    externalLauncher = (uri) async {
      launched.add(uri);
      return true;
    };
  });

  testWidgets('the account menu opens the developer card, and the card opens Instagram', (t) async {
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

    // the row is at the bottom of the menu, where the site keeps its last entry
    final row = find.byKey(const ValueKey('app_menu_row_developer'));
    await t.scrollUntilVisible(row, 160, scrollable: find.byType(Scrollable).last);
    expect(row, findsOneWidget);
    // the row's label is his own wording, exactly
    expect(find.text(developerName), findsOneWidget);
    // the item it replaced is not in this app's menu at all
    expect(find.text('اختصارات لوحة المفاتيح'), findsNothing);

    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await t.pump(const Duration(milliseconds: 100));
    var boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('/downloads/developer_menu_row.png').writeAsBytes(bytes!.buffer.asUint8List());
    });

    await t.tap(row);
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await t.pump(const Duration(milliseconds: 100));

    expect(find.byKey(const ValueKey('developer_card')), findsOneWidget);
    expect(
        find.descendant(
            of: find.byKey(const ValueKey('developer_card')),
            matching: find.text(developerName)),
        findsOneWidget);
    // the row behind the card carries the same words, so both read the same
    expect(find.text(developerName), findsNWidgets(2));

    boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('/downloads/developer_card_open.png').writeAsBytes(bytes!.buffer.asUint8List());
    });

    await t.tap(find.byKey(const ValueKey('developer_card')));
    await t.pump(const Duration(milliseconds: 100));
    expect(launched.map((u) => u.toString()), [developerInstagram]);
    expect(launched.single.host, 'www.instagram.com');
    expect(launched.single.path, '/mahm0ud_3li');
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
