import 'dart:io';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/feed/live_room_screen.dart';
import 'package:alsrori_app/utilities/live_api.dart';

import 'support/app_fonts.dart';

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

  testWidgets('the host in the same room', (t) async {
    t.view.physicalSize = const Size(1170, 2532);
    t.view.devicePixelRatio = 3.0;
    addTearDown(t.view.reset);

    liveGet = (p, q) async => wrap({
          'room': {
            'post_id': '367',
            'title': 'بث مباشر',
            'host_id': '194',
            'host_name': 'محمود علي',
            'host_verified': true,
            'started_at': DateTime.now().subtract(const Duration(minutes: 12, seconds: 4)).toIso8601String(),
            'ended': 0,
          },
          /* the host is looking at their own room */
          'me_id': '194',
          'viewers': 1284,
          'likes': 96,
          'ended': false,
          'access': 'open',
          'members': [
            {'user_id': '194', 'name': 'محمود علي', 'mode': 'host'},
            {'user_id': '502', 'name': 'سارة أحمد', 'mode': 'guest'},
          ],
          'levels': {'194': 'LV7', '502': 'LV3'},
          'comments': [
            {'id': '11', 'text': 'بث جميل ما شاء الله', 'user_id': '502', 'name': 'سارة أحمد'},
            {'id': '12', 'text': 'متابع من أول دقيقة', 'user_id': '503', 'name': 'نور'},
          ],
          'gifts_catalog': [
            {'gift_id': '1', 'name': 'وردة', 'price': 5},
            {'gift_id': '2', 'name': 'قلب', 'price': 10},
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
                hostVideo: () => Container(color: const Color(0xFF204020)),
                onEndLive: () {},
                onToggleMic: () {},
                onToggleCamera: () {},
                onFlipCamera: () {},
              ),
            ),
          ),
        );
      }),
    ));
    for (var i = 0; i < 30; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await t.pump(const Duration(milliseconds: 60));
      if (find.byKey(const ValueKey('live_input_bar')).evaluate().isNotEmpty) break;
    }
    expect(find.byKey(const ValueKey('live_bar_end')), findsOneWidget);
    await _frame(t, '/downloads/live_room_host.png');
  });
}
