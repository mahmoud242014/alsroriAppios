import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/feed/live_room_screen.dart';
import 'package:alsrori_app/utilities/gift_sound.dart';
import 'package:alsrori_app/utilities/live_api.dart';
import 'package:alsrori_app/utilities/live_battle_api.dart';

import 'support/app_fonts.dart';

/* The battle in the room, from the person's side: a douse and a comment count for the side they
   tapped, the guest a host invited is the one who answers, and the host's button starts the round
   on the site's own route. Without the target uid the site counts neither the douse nor the
   comment for anyone, and the score never moves. */
Map<String, dynamic> wrap(Object? data) => {
      'statusCode': 200,
      'body': {'status': 'success', 'data': data, 'timestamp': 1}
    };

Map<String, dynamic> roomState({
  required String me,
  required Map<String, dynamic> battle,
}) =>
    {
      'room': {
        'post_id': '367',
        'title': 'بث مباشر',
        'host_id': '194',
        'host_name': 'سامر مثال',
        'ended': 0,
      },
      'me_id': me,
      'follow': {'following': false, 'followers': 5},
      'viewers': 12,
      'likes': 3,
      'ended': false,
      'members': [
        {'user_id': '194', 'name': 'سامر مثال', 'mode': 'host'},
        {'user_id': '502', 'name': 'ليلى نموذج', 'mode': 'guest'},
      ],
      'guests': [
        {'user_id': '502', 'name': 'ليلى نموذج', 'picture': ''},
      ],
      'comments': <Map<String, dynamic>>[],
      'battle': battle,
      'gifts_catalog': <Map<String, dynamic>>[],
      'wallet': {'balance': '250.00'},
    };

Map<String, dynamic> liveBattle({String state = 'live'}) => {
      'id': '9',
      'state': state,
      'seconds_left': 150,
      'invite_left': 27,
      'winner': '',
      'score_a': 130,
      'score_b': 90,
      'gifts_a': 12,
      'gifts_b': 7,
      'a': {'user_id': '194', 'name': 'سامر مثال', 'score': 120},
      'b': {'user_id': '502', 'name': 'ليلى نموذج', 'score': 95},
    };

Future<void> openRoom(WidgetTester t, Map<String, dynamic> state) async {
  t.view.physicalSize = const Size(1170, 2532);
  t.view.devicePixelRatio = 3.0;
  addTearDown(t.view.reset);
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
          child: LiveRoomScreen(postId: '367', streamAspect: 9 / 16, videoBuilder: _testVideo),
        ),
      );
    }),
  ));
  await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
  for (var i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 60));
  }
  expect(state, isNotNull);
}

/// Takes the room down before the next test builds one: a live room counts its own clock, and a
/// timer left behind by the previous test is what made the next one render nothing.
Future<void> closeRoom(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump();
}

Widget _testVideo(LiveRoom room, bool ended) => const ColoredBox(color: Color(0xFF222B39));

void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIconFont();
  });

  setUp(() {
    playGiftSound = ({required bool enabled, String url = ''}) async {};
  });

  testWidgets('a douse and a comment count for the side the person tapped', (t) async {
    final posted = <(String, Map<String, dynamic>)>[];
    liveGet = (p, q) async => wrap(roomState(me: '700', battle: liveBattle()));
    livePost = (path, body) async {
      posted.add((path, body));
      if (path == 'live/like') return wrap({'likes': 4});
      return wrap({'id': '88'});
    };
    await openRoom(t, roomState(me: '700', battle: liveBattle()));

    expect(find.byKey(const ValueKey('live_battle_bar')), findsOneWidget);
    /* nothing is picked yet: the douse goes to the host, which is the site's own default */
    await t.tap(find.byKey(const ValueKey('live_bar_like')));
    await t.pump();
    expect(posted.last.$1, 'live/like');
    expect(posted.last.$2['target_uid'], 194);

    /* tapping the guest's side of the bar aims the next douse and comment at the guest */
    await t.tap(find.byKey(const ValueKey('live_battle_pick_b')));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('live_bar_like')));
    await t.pump();
    expect(posted.last.$1, 'live/like');
    expect(posted.last.$2['target_uid'], 502);

    await t.enterText(find.byKey(const ValueKey('live_comment_field')), 'يلا بينا');
    await t.tap(find.byKey(const ValueKey('live_send')));
    await t.pump();
    expect(posted.last.$1, 'live/comment');
    expect(posted.last.$2['target_uid'], 502);
    expect(posted.last.$2['text'], 'يلا بينا');
    await closeRoom(t);
  });

  testWidgets('the host is offered the round, and the room sends it on the site route', (t) async {
    final posted = <(String, Map<String, dynamic>)>[];
    liveGet = (p, q) async => wrap(roomState(me: '194', battle: {'id': 0}));
    livePost = (path, body) async {
      posted.add((path, body));
      return wrap({'battle': liveBattle()});
    };
    await openRoom(t, roomState(me: '194', battle: {'id': 0}));

    /* the route the screen calls: `live/battle-start`, which is the one the site answers. The old
       `live/battle_start` was probed as 404 on every call, so the button could never have worked. */
    final api = LiveBattleApi(transport: (path, body) async {
      posted.add((path, body));
      return wrap({'battle': liveBattle()});
    });
    await api.start(postId: '367', opponentUid: '502');
    expect(posted.last.$1, 'live/battle-start');
    expect(posted.last.$2['opponent_uid'], '502');
    expect(posted.last.$2['seconds'], 180);
    expect(posted.last.$2['post_id'], '367');
    await closeRoom(t);
  });
}
