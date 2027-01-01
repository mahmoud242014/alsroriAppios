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

Future<void> _open(WidgetTester t, {Map<String, dynamic>? battle}) async {
  /* a fresh localization tree per test: reusing the previous test's EasyLocalization element
     leaves the second room unbuilt, which reads as an empty screen */
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(milliseconds: 10));
  t.view.physicalSize = const Size(360 * 3, 800 * 3);
  t.view.devicePixelRatio = 3.0;
  addTearDown(t.view.reset);
  liveGet = (p, q) async {
    if (p.contains('viewers')) {
      /* the site answers {viewers: [...]}, not a bare list */
      return wrap({
        'viewers': [
          {'user_id': '502', 'name': 'سارة أحمد', 'level': 'LV3'},
          {'user_id': '503', 'name': 'نور', 'level': 'LV2'},
        ]
      });
    }
    if (p.contains('gifts')) {
      return wrap({
        'gifts': [
          {'gift_id': '1', 'name': 'وردة', 'price': 5},
          {'gift_id': '2', 'name': 'قلب', 'price': 10},
          {'gift_id': '3', 'name': 'تاج', 'price': 50},
          {'gift_id': '4', 'name': 'صاروخ', 'price': 200},
          {'gift_id': '5', 'name': 'دبدوب', 'price': 25},
          {'gift_id': '6', 'name': 'آيس كريم', 'price': 8},
        ],
        'wallet': {'balance': '250.00'},
        'currency': 'ج.م',
      });
    }
    return wrap({
      'room': {
        'post_id': '367',
        'title': 'بث مباشر',
        'host_id': '194',
        'host_name': 'محمود علي',
        'host_verified': true,
        'started_at': DateTime.now().subtract(const Duration(minutes: 12)).toIso8601String(),
        'ended': 0,
      },
      'me_id': '501',
      'viewers': 1284,
      'likes': 96,
      'ended': false,
      'access': 'open',
      'members': [
        {'user_id': '194', 'name': 'محمود علي', 'mode': 'host'},
        /* no guest: this frame is the single stage, which is the case the owner photographed */
        {'user_id': '502', 'name': 'سارة أحمد', 'mode': 'viewer'},
        {'user_id': '503', 'name': 'نور', 'mode': 'viewer'},
      ],
      'levels': {'194': 'LV7', '502': 'LV3', '503': 'LV2'},
      /* the site's heart rows: they float over the picture, they are not chat lines */
      'hearts': [
        {'id': '901', 'name': 'سارة أحمد'},
        {'id': '902', 'name': 'سارة أحمد'},
        {'id': '903', 'name': 'نور'},
      ],
      'comments': [
        {'id': '11', 'text': 'بث جميل ما شاء الله', 'user_id': '502', 'name': 'سارة أحمد'},
        {'id': '12', 'text': 'متابع من أول دقيقة', 'user_id': '503', 'name': 'نور'},
      ],
      if (battle != null) 'battle': battle,
      'gifts_catalog': [
        {'gift_id': '1', 'name': 'وردة', 'price': 5},
        {'gift_id': '2', 'name': 'قلب', 'price': 10},
        {'gift_id': '3', 'name': 'تاج', 'price': 50},
        {'gift_id': '4', 'name': 'صاروخ', 'price': 200},
        {'gift_id': '5', 'name': 'دبدوب', 'price': 25},
        {'gift_id': '6', 'name': 'آيس كريم', 'price': 8},
      ],
      'wallet': {'balance': '250.00'},
    });
  };

  await t.pumpWidget(EasyLocalization(
    supportedLocales: const [Locale('ar', 'SA')],
    path: 'assets/translations',
    fallbackLocale: const Locale('ar', 'SA'),
    startLocale: const Locale('ar', 'SA'),
    child: Builder(builder: (context) {
      /* the boundary wraps the whole app, not the room: a sheet lives in the navigator's overlay
         above the room, and a boundary inside the room would photograph a screen with no sheet */
      return RepaintBoundary(
        key: const ValueKey('frame'),
        child: MaterialApp(
        theme: ThemeData.dark(),
        locale: const Locale('ar', 'SA'),
        localizationsDelegates: context.localizationDelegates,
        supportedLocales: context.supportedLocales,
        home: const Directionality(
          textDirection: ui.TextDirection.rtl,
          child: LiveRoomScreen(postId: '367', streamAspect: 9 / 16),
        ),
      ));
    }),
  ));
  await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
  for (var i = 0; i < 20; i++) {
    await t.pump(const Duration(milliseconds: 60));
    if (find.byKey(const ValueKey('live_input_bar')).evaluate().isNotEmpty) break;
  }
}

void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIconFont();
  });

  testWidgets('the live room fills the phone', (t) async {
    await _open(t);
    expect(find.byKey(const ValueKey('live_input_bar')), findsOneWidget);
    expect(find.byKey(const ValueKey('live_stream_frame')), findsOneWidget);

    /* the picture covers the screen: no black column on either side of it */
    final stage = t.getRect(find.byKey(const ValueKey('live_stream_frame')));
    expect(stage.width, greaterThan(360 - 1), reason: 'the stream must span the full width');
    expect(stage.height, greaterThan(800 * 0.6), reason: 'the stream must span most of the height');

    /* the tools sit on their own line, above the field, and neither is cut */
    final bar = t.getRect(find.byKey(const ValueKey('live_input_bar')));
    final field = t.getRect(find.byKey(const ValueKey('live_comment_field')));
    final people = t.getRect(find.byKey(const ValueKey('live_bar_people')));
    expect(people.bottom, lessThanOrEqualTo(field.top + 2),
        reason: 'the tool icons must not sit inside the comment field');
    expect(field.width, greaterThan(120), reason: 'the comment field must keep a usable width');
    expect(bar.bottom, lessThanOrEqualTo(800 + 1));

    /* a heart is not a message: the talk carries comments only */
    expect(find.textContaining('أعجب بالبث'), findsNothing,
        reason: 'a heart must not become a chat line');
    expect(find.textContaining('بث جميل ما شاء الله', findRichText: true), findsOneWidget);

    await _frame(t, '/downloads/live_full_360.png');
  });
}
