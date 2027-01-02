import 'dart:io';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/feed/live_room_screen.dart';
import 'package:alsrori_app/utilities/gift_sound.dart';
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

Widget _testVideo(LiveRoom room, bool ended) => const ColoredBox(color: Color(0xFF222B39));

void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIconFont();
  });

  setUp(() {
    /* no audio platform exists in the harness: the sound is a seam, and without replacing it the
       plugin's own global stream throws before the room draws */
    playGiftSound = ({required bool enabled, String url = ''}) async {};
  });

  testWidgets('live room with a battle running', (t) async {
    t.view.physicalSize = const Size(1170, 2532);
    t.view.devicePixelRatio = 3.0;
    addTearDown(t.view.reset);

    var showGift = false;
    var followed = false;
    livePost = (path, body) async {
      expect(path, 'live/follow');
      expect(body, {'post_id': '367'});
      followed = true;
      return wrap({'following': true, 'followers': 6});
    };
    liveGet = (p, q) async => wrap({
          'room': {
            'post_id': '367',
            'title': 'بث مباشر',
            'host_id': '194',
            'host_name': 'سامر مثال',
            'started_at': DateTime.now().subtract(const Duration(minutes: 3)).toIso8601String(),
            'ended': 0,
          },
          'me_id': '501',
          'follow': {'following': followed, 'followers': 5},
          'viewers': 412,
          'likes': 61,
          'ended': false,
          'members': [
            {'user_id': '194', 'name': 'سامر مثال', 'mode': 'host'},
            {'user_id': '502', 'name': 'ليلى نموذج', 'mode': 'guest'},
          ],
          'levels': {'194': 'LV7', '502': 'LV3'},
          'comments': [
            {'id': '11', 'text': 'التحدي حلو', 'user_id': '502', 'name': 'ليلى نموذج'},
          ],
          /* the flat fields are the ones the server counts, and they are what the bar shows; the
             nested numbers sit beside them and are never added to them */
          'battle': {
            'id': '9',
            'state': 'live',
            'seconds_left': 187,
            'winner': '',
            'score_a': 130,
            'score_b': 90,
            'gifts_a': 12,
            'gifts_b': 7,
            'likes_a': 40,
            'likes_b': 22,
            'interactions_a': 6,
            'interactions_b': 3,
            'a': {'user_id': '194', 'name': 'سامر مثال', 'level': 'LV7', 'score': 120, 'wins': 2},
            'b': {'user_id': '502', 'name': 'ليلى نموذج', 'level': 'LV3', 'score': 95, 'wins': 1},
          },
          if (showGift) 'gifts': [
            {'id': '35', 'gift_id': '1', 'name': 'وردة', 'from': 'ليلى نموذج', 'amount': 5},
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
          home: const Directionality(
            textDirection: ui.TextDirection.rtl,
            child: RepaintBoundary(
              key: ValueKey('frame'),
              child: LiveRoomScreen(postId: '367', streamAspect: 9 / 16, videoBuilder: _testVideo),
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
    final bar = t.getRect(find.byKey(const ValueKey('live_battle_bar')));
    final clock = t.getRect(find.byKey(const ValueKey('live_battle_clock')));
    final host = t.getRect(find.byKey(const ValueKey('live_tile_host')));
    final guest = t.getRect(find.byKey(const ValueKey('live_tile_502')));
    /* the two seats share the stage as 16:9 frames, and the bar sits across the top of the picture
       without covering either face */
    expect(host.height, closeTo(host.width * 16 / 9, .5));
    expect(host.top, guest.top);
    expect(host.bottom, guest.bottom);
    /* symmetric insets, one gap between the two seats */
    expect(390 - guest.right, closeTo(host.left, .01));
    expect(guest.left - host.right, inInclusiveRange(1, 8));
    expect(host.width, guest.width);
    /* the strip lives under the room's own top bar, and the seats start below it */
    final header = t.getRect(find.byKey(const ValueKey('live_room_header')));
    expect(bar.top, greaterThanOrEqualTo(header.top));
    expect(bar.bottom, greaterThanOrEqualTo(header.bottom));
    expect(bar.bottom, lessThanOrEqualTo(host.top));
    expect(bar.width, greaterThan(300));
    expect(clock.center.dx, closeTo(195, .01));
    /* the site's flat scores, not the nested ones and not their sum */
    final scoreA = t.widget<Text>(find.byKey(const ValueKey('live_battle_score_a'))).data ?? '';
    final scoreB = t.widget<Text>(find.byKey(const ValueKey('live_battle_score_b'))).data ?? '';
    expect(scoreA, startsWith('130'));
    expect(scoreB, startsWith('90'));
    final shareA = t.getRect(find.byKey(const ValueKey('live_battle_share_a')));
    final shareB = t.getRect(find.byKey(const ValueKey('live_battle_share_b')));
    /* the share bar is the two flat scores as much of one strip as they hold */
    expect(shareA.width / (shareA.width + shareB.width), closeTo(130 / 220, .01));
    final hostName = t.getRect(find.byKey(const ValueKey('live_tile_name_194')));
    final guestName = t.getRect(find.byKey(const ValueKey('live_tile_name_502')));
    expect(hostName.center.dx, inInclusiveRange(host.left, host.right));
    expect(guestName.center.dx, inInclusiveRange(guest.left, guest.right));
    await _frame(t, '/downloads/live_room_battle.png');
    showGift = true;
    await t.pump(const Duration(seconds: 5));
    await t.pump(const Duration(milliseconds: 650));
    final gift = find.byKey(const ValueKey('gift_line'));
    expect(gift, findsOneWidget);
    expect(find.byKey(const ValueKey('live_gift_line_35')), findsNothing);
    final banner = t.getRect(gift);
    /* the banner is centred on the room; where it sits vertically is the overlay's business and its
       exact height at this instant is the animation's */
    expect(banner.center.dx, closeTo((host.left + guest.right) / 2, 1));
    expect(banner.top, greaterThanOrEqualTo(0));
    expect(banner.bottom, lessThanOrEqualTo(844));
    await _frame(t, '/downloads/live_room_gift_banner.png');
    final follow = find.byKey(const ValueKey('live_follow_host'));
    expect(follow, findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('live_tile_502')), matching: follow), findsNothing);
    await t.tap(follow);
    await t.pump();
    expect(followed, isTrue);
    expect(t.widget<TextButton>(follow).onPressed, isNull, reason: 'live does not offer unfollow');
  });
}
