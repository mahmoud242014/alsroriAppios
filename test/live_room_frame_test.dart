import 'dart:io';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/feed/live_room_screen.dart';
import 'package:alsrori_app/utilities/live_api.dart';

import 'support/app_fonts.dart';

/// A phone-width frame of the live room, with the room's own shapes: a host and a guest on the
/// stage, the level chips on the comment lines, a join, a like, a gift, and the gift strip.
///
/// The harness has no network, so every photo draws its initial and every remote image is empty.
/// That is a limit of the harness, not of the screen: on a device the same cells carry the photos.
Map<String, dynamic> wrap(Object? data) => {
      'statusCode': 200,
      'body': {'status': 'success', 'data': data, 'timestamp': 1}
    };

void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIconFont();
  });

  testWidgets('live room stage at phone width', (t) async {
    t.view.physicalSize = const Size(1170, 2532);
    t.view.devicePixelRatio = 3.0;
    addTearDown(t.view.reset);

    final started = DateTime.now().subtract(const Duration(minutes: 12, seconds: 4));
    liveGet = (p, q) async => wrap({
          'room': {
            'post_id': '367',
            'title': 'بث مباشر',
            'host_id': '194',
            'host_name': 'محمود علي',
            'host_verified': true,
            'started_at': started.toIso8601String(),
            'ended': 0,
          },
          'me_id': '501',
          'viewers': 1284,
          'likes': 96,
          'ended': false,
          'access': 'open',
          'members': [
            {'user_id': '194', 'name': 'محمود علي', 'mode': 'host'},
            {'user_id': '502', 'name': 'سارة أحمد', 'mode': 'guest'},
            {'user_id': '503', 'name': 'نور', 'mode': 'viewer'},
          ],
          'levels': {'194': 'LV7', '502': 'LV3', '503': 'LV2'},
          'comments': [
            {'id': '11', 'text': 'بث جميل ما شاء الله', 'user_id': '502', 'name': 'سارة أحمد'},
            {'id': '12', 'text': 'متابع من أول دقيقة', 'user_id': '503', 'name': 'نور'},
            {'id': '13', 'text': 'أهلاً بيكم جميعًا', 'user_id': '194', 'name': 'محمود علي'},
          ],
          'joins': [
            {'id': '31', 'user_id': '503', 'name': 'نور'},
          ],
          'hearts': [
            {'id': '41', 'name': 'سارة أحمد'},
          ],
          'hearts_total': 96,
          'gifts': [
            {
              'id': '51',
              'gift_id': '1',
              'name': 'وردة',
              'from': 'نور',
              'amount': 5,
            },
          ],
          'gifts_catalog': [
            {'gift_id': '1', 'name': 'وردة', 'price': 5},
            {'gift_id': '2', 'name': 'قلب', 'price': 10},
            {'gift_id': '3', 'name': 'تاج', 'price': 50},
          ],
          'wallet': {'balance': '250.00'},
        });

    /* the app runs in Arabic, right to left: a frame in English and LTR would judge a screen that
       never ships */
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
          home: const Directionality(
            textDirection: ui.TextDirection.rtl,
            child: RepaintBoundary(
              key: ValueKey('frame'),
              child: LiveRoomScreen(
                postId: '367',
                streamAspect: 9 / 16,
              ),
            ),
          ),
        );
      }),
    ));
    /* the translation asset is read off disk: give it real time, then pump the frame */
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }

    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('/downloads/live_room_stage.png').writeAsBytes(bytes!.buffer.asUint8List());
    });
    /* the room keeps polling by design; stopping the clock lets the test finish */
    await t.pump(const Duration(seconds: 1));
  });
}
