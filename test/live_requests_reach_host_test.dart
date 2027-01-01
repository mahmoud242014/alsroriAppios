import 'dart:io';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/feed/live_room_screen.dart';
import 'package:alsrori_app/utilities/live_api.dart';

import 'support/app_fonts.dart';

/// The owner's complaint: someone asked to join from the web and the host's phone never said so.
/// The host's screen is the room, and the room poll carries the queue, so the ask shows on the stage
/// without opening anything.
Map<String, dynamic> wrap(Object? data) => {
      'statusCode': 200,
      'body': {'status': 'success', 'data': data, 'timestamp': 1}
    };

void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIconFont();
  });

  testWidgets('a waiting person shows on the host stage and the sheet names them', (t) async {
    t.view.physicalSize = const Size(1170, 2532);
    t.view.devicePixelRatio = 3.0;
    addTearDown(t.view.reset);

    liveGet = (p, q) async => wrap({
          'room': {
            'post_id': '368',
            'title': 'بث مباشر',
            'host_id': '501',
            'host_name': 'Test Host',
            'started_at': DateTime.now().subtract(const Duration(minutes: 2)).toIso8601String(),
            'ended': 0,
          },
          /* the host is 501, so the queue is theirs to answer */
          'me_id': '501',
          'viewers': 3,
          'likes': 1,
          'ended': false,
          'access': 'open',
          'requests': [
            {'user_id': '502', 'name': 'Test Guest Two', 'picture': '', 'note': 'بستنى من الصبح'},
          ],
          'members': [
            {'user_id': '501', 'name': 'Test Host', 'mode': 'host'},
          ],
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
              child: const LiveRoomScreen(postId: '368'),
            ),
          ),
        );
      }),
    ));
    for (var i = 0; i < 40 && find.byKey(const ValueKey('live_requests_banner')).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await t.pump(const Duration(milliseconds: 50));
    }

    expect(find.byKey(const ValueKey('live_requests_banner')), findsOneWidget,
        reason: 'the queue must reach the host without opening a sheet');
    expect(find.textContaining('1'), findsWidgets);

    /* the picture: the host's own stage with the waiting chip on it */
    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('/downloads/live_requests_banner.png').writeAsBytes(bytes!.buffer.asUint8List());
    });

    await t.tap(find.byKey(const ValueKey('live_requests_banner')));
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 120));
    }
    expect(find.text('Test Guest Two'), findsWidgets);
  });
}
