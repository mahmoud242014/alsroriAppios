@Tags(['live'])
library;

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
import 'package:alsrori_app/utilities/functions.dart' show sendAPIRequest;

import 'support/app_fonts.dart';

class _Disk extends AssetLoader {
  const _Disk();
  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async =>
      Map<String, dynamic>.from(jsonDecode(
          await File('$path/${locale.languageCode}-${locale.countryCode}.json')
              .readAsString()) as Map);
}

/// The reply the app posts, and the marker the read-back looks for.
const replyText = 'رد من التطبيق للتأكد من مسار الإرسال.';

void main() {
  final cookie = Platform.environment['ALR_COOKIE'] ?? '';

  setUpAll(() async {
    await loadAppFonts();
    await loadIconFont();
    SharedPreferences.setMockInitialValues({'x-lang': 'ar'});
    await EasyLocalization.ensureInitialized();
  });

  testWidgets('thread 2 read back live, with the reply the app posted', (t) async {
    if (cookie.isEmpty) return;
    HttpOverrides.global = null; // real network: this test talks to the live site
    // reads go out with the session cookie; writes go out through the app's own write seam
    debugForumsApi = (endpoint, q) async => await sendAPIRequest(endpoint,
        queryParameters: q?.map((k, v) => MapEntry(k, '$v')),
        headers: {'Cookie': cookie});
    forumsWriter = (path, body) async {
      final r = await sendAPIRequest(path, method: 'POST', body: body, headers: {'Cookie': cookie});
      // ignore: avoid_print
      print('WRITE $path $body -> ${r['statusCode']} ${r['body']}');
      return r;
    };

    // a tall viewport: the composer sheet is taller than a short screen
    t.view.physicalSize = const Size(412 * 3, 1500 * 3);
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

    // the thread and its replies arrive from the live site
    for (var i = 0; i < 120 && find.byKey(const Key('reply_2')).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await t.pump(const Duration(milliseconds: 60));
    }
    expect(find.byKey(const Key('reply_2')), findsOneWidget);

    // the reply as the app draws it after the write
    for (var i = 0; i < 120 && find.textContaining(replyText).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await t.pump(const Duration(milliseconds: 60));
    }
    expect(find.textContaining(replyText), findsWidgets);

    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('/downloads/forums_thread_after_reply.png').writeAsBytes(bytes!.buffer.asUint8List());
    });
    await t.pump(const Duration(seconds: 2));
  });
}
