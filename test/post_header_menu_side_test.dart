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

import 'package:alsrori_app/widgets/post_card.dart';

import 'support/app_fonts.dart';

class _Disk extends AssetLoader {
  const _Disk();
  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async =>
      Map<String, dynamic>.from(jsonDecode(
          await File('$path/${locale.languageCode}-${locale.countryCode}.json')
              .readAsString()) as Map);
}

Map<String, dynamic> _post() => {
      'post_id': '28',
      'post_type': 'text',
      'privacy': 'public',
      'time': DateTime.now().toUtc().subtract(const Duration(hours: 5)).toString().split('.').first,
      'text_plain': 'صورة اختيار الذكريات',
      'post_author_name': 'Play Review',
      'post_author_picture': '',
      'reactions_total_count': 0,
      'comments': '0',
      'shares': '0',
      'i_react': false,
      'manage_post': '1',
      'i_save': false,
    };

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
    PostCard.debugAvatarBuilder = (url) => const CircleAvatar(
        radius: 20, backgroundColor: Color(0xFF4B3F9E), child: Text('PR'));
  });

  testWidgets('the post menu sits beside the author picture, on its left, in Arabic', (t) async {
    t.view.physicalSize = const Size(393 * 3, 700 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);

    await t.pumpWidget(EasyLocalization(
      supportedLocales: const [Locale('ar', 'SA')],
      path: 'assets/translations',
      assetLoader: const _Disk(),
      fallbackLocale: const Locale('ar', 'SA'),
      startLocale: const Locale('ar', 'SA'),
      child: Builder(builder: (context) => ProviderScope(
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData.light(),
          locale: context.locale,
          localizationsDelegates: context.localizationDelegates,
          supportedLocales: context.supportedLocales,
          home: RepaintBoundary(
              key: const ValueKey('frame'),
            child: Scaffold(
              body: ListView(children: [
                RepaintBoundary(
                  key: const ValueKey('header'),
                  child: PostCard(post: _post()),
                ),
              ]),
            ),
          ),
        ),
      )),
    ));
    for (var i = 0; i < 20; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await t.pump(const Duration(milliseconds: 60));
    }

    // ignore: avoid_print
    print('DIRECTION ' + Directionality.of(t.element(find.byKey(const Key('post_menu')))).toString());
    final avatar = t.getRect(find.byType(CircleAvatar).first);
    final menu = t.getRect(find.byKey(const Key('post_menu')));
    // The author's picture is the right-hand edge of the header in Arabic; the menu sits at its
    // left, inside the header row, not out at the card's far edge.
    expect(menu.right, lessThanOrEqualTo(avatar.left + 1),
        reason: 'the menu is to the left of the picture');
    expect(avatar.center.dx, greaterThan(menu.center.dx),
        reason: 'the picture stays on the right');
    expect(menu.center.dx, greaterThan(t.getRect(find.byType(Card)).left + 40),
        reason: 'the menu is beside the picture, not pinned to the far edge');

    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('/downloads/post_header_menu_side.png').writeAsBytes(bytes!.buffer.asUint8List());
    });
    await t.pump(const Duration(seconds: 1));
  });
  testWidgets('the options sheet opens under that control, on the left', (t) async {
    t.view.physicalSize = const Size(393 * 3, 700 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);

    await t.pumpWidget(EasyLocalization(
      supportedLocales: const [Locale('ar', 'SA')],
      path: 'assets/translations',
      assetLoader: const _Disk(),
      fallbackLocale: const Locale('ar', 'SA'),
      startLocale: const Locale('ar', 'SA'),
      child: Builder(builder: (context) => ProviderScope(
        child: RepaintBoundary(
          key: const ValueKey('frame'),
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: ThemeData.light(),
            locale: context.locale,
            localizationsDelegates: context.localizationDelegates,
            supportedLocales: context.supportedLocales,
            home: Scaffold(body: ListView(children: [PostCard(post: _post())])),
          ),
        ),
      )),
    ));
    for (var i = 0; i < 20; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await t.pump(const Duration(milliseconds: 60));
    }
    final menu = t.getRect(find.byKey(const Key('post_menu')));
    await t.tap(find.byKey(const Key('post_menu')));
    await t.pumpAndSettle();

    expect(find.text(tr('Save post')), findsOneWidget);
    final item = t.getRect(find.text(tr('Save post')));
    expect(item.center.dx, lessThan(menu.center.dx + 120),
        reason: 'the sheet hangs from the control, not from the far side of the card');

    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('/downloads/post_header_menu_open.png').writeAsBytes(bytes!.buffer.asUint8List());
    });
    await t.pump(const Duration(seconds: 1));
  });

}
