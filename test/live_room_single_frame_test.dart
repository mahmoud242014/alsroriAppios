import 'dart:io';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/feed/live_room_screen.dart';
import 'package:alsrori_app/utilities/live_api.dart';

import 'support/app_fonts.dart';

/// A host alone in the room, at phone proportions: the picture keeps its own shape and sits
/// centred, and the room's cover fills behind it instead of two black bars. The harness has no
/// network, so the cover is empty here and the fill falls back to black; on a device the same
/// place carries the blurred cover.
Map<String, dynamic> wrap(Object? data) => {
      'statusCode': 200,
      'body': {'status': 'success', 'data': data, 'timestamp': 1}
    };

Future<void> _frame(WidgetTester t, String path) async {
  final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
  await t.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2.0);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    await File(path).writeAsBytes(bytes!.buffer.asUint8List());
  });
  await t.pump(const Duration(seconds: 1));
}

void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIconFont();
  });

  testWidgets('a host alone keeps his own shape, with the room behind him', (t) async {
    t.view.physicalSize = const Size(1170, 2532);
    t.view.devicePixelRatio = 3.0;
    addTearDown(t.view.reset);

    liveCoverImage = (_) => MemoryImage(File('test/fixtures_frame_thumb.png').readAsBytesSync());
    addTearDown(() => liveCoverImage = null);
    liveGet = (p, q) async => wrap({
          'room': {
            'post_id': '367',
            'title': 'بث مباشر',
            'host_id': '194',
            'host_name': 'محمود علي',
            'host_verified': 1,
            'started_at': '2026-12-22 12:00:00',
            /* a local still stands in for the room's cover, so the blurred fill behind the
               picture can be looked at without a network in the harness */
            'cover': 'local://cover',
          },
          'me_id': '194',
          'viewers': 1284,
          'likes': 0,
          'access': 'host',
          'members': [
            {'user_id': '194', 'name': 'محمود علي', 'mode': 'host'},
          ],
          'comments': [
            {'id': '11', 'text': 'بث جميل ما شاء الله', 'user_id': '502', 'name': 'سارة أحمد'},
          ],
          'gifts_catalog': [
            {'gift_id': '1', 'name': 'وردة', 'price': 5},
          ],
          'wallet': {'balance': '250.00'},
        });

    await t.pumpWidget(EasyLocalization(
      supportedLocales: const [Locale('ar', 'SA')],
      path: 'assets/translations',
      fallbackLocale: const Locale('ar', 'SA'),
      startLocale: const Locale('ar', 'SA'),
      child: Builder(builder: (context) {
        return MaterialApp(
          theme: ThemeData.dark(),
          locale: const Locale('ar', 'SA'),
          localizationsDelegates: context.localizationDelegates,
          supportedLocales: context.supportedLocales,
          home: Directionality(
            textDirection: ui.TextDirection.rtl,
            child: RepaintBoundary(
              key: const ValueKey('frame'),
              child: LiveRoomScreen(
                postId: '367',
                streamAspect: 9 / 16,
                hostVideo: () => Container(
                  key: const ValueKey('fake_host_picture'),
                  color: const Color(0xFF2E5D3A),
                  alignment: Alignment.center,
                  child: const Icon(Icons.videocam, color: Colors.white24, size: 48),
                ),
              ),
            ),
          ),
        );
      }),
    ));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }

    expect(find.byKey(const ValueKey('live_single_stage')), findsOneWidget);
    final frame = t.getSize(find.byKey(const ValueKey('live_stream_frame')));
    expect(frame.width / frame.height, closeTo(9 / 16, 0.03));
    await _frame(t, '/downloads/live_room_single.png');
  });
}
