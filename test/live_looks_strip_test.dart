import 'dart:io';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/feed/live_room_screen.dart';
import 'package:alsrori_app/utilities/live_api.dart';

import 'support/app_fonts.dart';

/// The host's four looks. Agora ships smoothing and lightening, not the site's colour maths, so the
/// strip offers what the SDK can actually do, and the engine is what receives the choice.
Map<String, dynamic> wrap(Object? data) => {
      'statusCode': 200,
      'body': {'status': 'success', 'data': data, 'timestamp': 1}
    };

void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIconFont();
  });

  testWidgets('the host picks a look and the engine is told which one', (t) async {
    t.view.physicalSize = const Size(1170, 2532);
    t.view.devicePixelRatio = 3.0;
    addTearDown(t.view.reset);

    final looks = <String>[];
    liveGet = (p, q) async => wrap({
          'room': {
            'post_id': '368',
            'host_id': '501',
            'host_name': 'Test Host',
            'started_at': DateTime.now().subtract(const Duration(minutes: 1)).toIso8601String(),
            'ended': 0,
          },
          'me_id': '501',
          'viewers': 2,
          'likes': 0,
          'ended': false,
          'access': 'open',
          'comments': const [],
        });

    await t.pumpWidget(EasyLocalization(
      supportedLocales: const [Locale('ar', 'SA')],
      path: 'assets/translations',
      fallbackLocale: const Locale('ar', 'SA'),
      startLocale: const Locale('ar', 'SA'),
      child: Builder(builder: (context) {
        return MaterialApp(
          theme: ThemeData.dark(),
          locale: context.locale,
          localizationsDelegates: context.localizationDelegates,
          supportedLocales: context.supportedLocales,
          home: Directionality(
            textDirection: ui.TextDirection.rtl,
            child: RepaintBoundary(
              key: const ValueKey('frame'),
              child: LiveRoomScreen(
                postId: '368',
                onLook: (l) async => looks.add(l),
                onToggleCamera: () {},
                onToggleMic: () {},
                onFlipCamera: () {},
                onEndLive: () {},
              ),
            ),
          ),
        );
      }),
    ));
    for (var i = 0; i < 30 && find.byKey(const ValueKey('live_bar_looks')).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await t.pump(const Duration(milliseconds: 50));
    }

    /* the strip is open on arrival now: it was behind an icon nobody found, which read as the
       filters not existing. The icon hides and shows it. */
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(milliseconds: 80));
    }
    expect(find.byKey(const ValueKey('live_looks_strip')), findsOneWidget);
    expect(find.byKey(const ValueKey('live_look_soft')), findsOneWidget);

    await t.tap(find.byKey(const ValueKey('live_look_soft')));
    await t.pump(const Duration(milliseconds: 80));
    expect(looks, ['soft'], reason: 'the engine is what applies the look, not the strip');

    await t.tap(find.byKey(const ValueKey('live_look_none')));
    await t.pump(const Duration(milliseconds: 80));
    expect(looks, ['soft', '']);

    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('/downloads/live_looks.png').writeAsBytes(bytes!.buffer.asUint8List());
    });
  });
}
