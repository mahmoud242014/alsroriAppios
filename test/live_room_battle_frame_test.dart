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

  testWidgets('live room with a battle running', (t) async {
    t.view.physicalSize = const Size(1170, 2532);
    t.view.devicePixelRatio = 3.0;
    addTearDown(t.view.reset);

    liveGet = (p, q) async => wrap({
          'room': {
            'post_id': '367',
            'title': 'بث مباشر',
            'host_id': '194',
            'host_name': 'محمود علي',
            'started_at': DateTime.now().subtract(const Duration(minutes: 3)).toIso8601String(),
            'ended': 0,
          },
          'me_id': '194',
          'viewers': 412,
          'likes': 61,
          'ended': false,
          'members': [
            {'user_id': '194', 'name': 'محمود علي', 'mode': 'host'},
            {'user_id': '502', 'name': 'سارة أحمد', 'mode': 'guest'},
          ],
          'levels': {'194': 'LV7', '502': 'LV3'},
          'comments': [
            {'id': '11', 'text': 'التحدي حلو', 'user_id': '502', 'name': 'سارة أحمد'},
          ],
          'battle': {
            'id': '9',
            'state': 'live',
            'seconds_left': 187,
            'winner': '',
            'a': {'user_id': '194', 'name': 'محمود علي', 'level': 'LV7', 'score': 120, 'wins': 2},
            'b': {'user_id': '502', 'name': 'سارة أحمد', 'level': 'LV3', 'score': 95, 'wins': 1},
          },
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
          home: const Directionality(
            textDirection: ui.TextDirection.rtl,
            child: RepaintBoundary(
              key: ValueKey('frame'),
              child: LiveRoomScreen(postId: '367', streamAspect: 9 / 16),
            ),
          ),
        );
      }),
    ));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }

    expect(find.byKey(const ValueKey('live_battle_bar')), findsOneWidget);
    expect(find.byKey(const ValueKey('live_battle_clock')), findsOneWidget);
    await _frame(t, '/downloads/live_room_battle.png');
  });
}
