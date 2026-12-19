import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/providers/user_provider.dart';
import 'package:alsrori_app/screens/feed/forums_screen.dart';

import 'support/app_fonts.dart';

class _Disk extends AssetLoader {
  const _Disk();
  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async =>
      Map<String, dynamic>.from(jsonDecode(
          await File('$path/${locale.languageCode}-${locale.countryCode}.json')
              .readAsString()) as Map);
}

/// The thread answer captured from the live site, with the avatar urls dropped so no image loads.
Map<String, dynamic> thread() {
  final d = Map<String, dynamic>.from(jsonDecode(
      File('/downloads/forums_live.json').readAsStringSync()) as Map);
  final body = Map<String, dynamic>.from(d['thread']['body'] as Map);
  final data = Map<String, dynamic>.from(body['data'] as Map);
  final replies = (data['replies'] as List)
      .map((r) => Map<String, dynamic>.from(r as Map)..remove('user_picture'))
      .toList();
  data['replies'] = replies;
  body['data'] = data;
  return {'statusCode': 200, 'body': body};
}

void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIconFont();
    SharedPreferences.setMockInitialValues({'x-lang': 'ar'});
    await EasyLocalization.ensureInitialized();
    debugForumsApi = (endpoint, q) async => thread();
  });

  testWidgets('the composer on a short screen keeps Post inside the screen', (t) async {
    // a short phone: 412 x 640
    t.view.physicalSize = const Size(412 * 3, 640 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);

    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.read(userProvider.notifier).set({'user_id': '194', 'user_name': 'playreview'});

    await t.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: EasyLocalization(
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
                child: const ThreadScreen(threadId: '2'),
              ),
            ),
          );
        }),
      ),
    ));

    for (var i = 0; i < 60 && find.byKey(const Key('reply_2')).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 30)));
      await t.pump(const Duration(milliseconds: 60));
    }
    expect(find.byKey(const Key('reply_2')), findsOneWidget);

    await t.tap(find.byKey(const ValueKey('new-reply')));
    await t.pump();
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('forum-send')), findsOneWidget);
    // ignore: avoid_print
    print('SHEET ${t.getRect(find.byType(BottomSheet))} POST ${t.getRect(find.byKey(const ValueKey('forum-send')))}');

    final rect = t.getRect(find.byKey(const ValueKey('forum-send')));
    final screen = t.view.physicalSize / t.view.devicePixelRatio;
    expect(rect.bottom <= screen.height, isTrue,
        reason: 'Post must sit inside the ${screen.height}px screen, was at ${rect.bottom}');
    expect(rect.top >= 0, isTrue);

    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('/downloads/forums_composer_short.png').writeAsBytes(bytes!.buffer.asUint8List());
    });
    await t.pump(const Duration(seconds: 2));
  });
}
