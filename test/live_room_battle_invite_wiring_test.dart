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

/* The guest's side of a battle, in its own file: a live room counts a clock of its own, and two
   rooms in one test file leave the second one unable to load. */
void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIconFont();
  });

  setUp(() {
    playGiftSound = ({required bool enabled, String url = ''}) async {};
  });

  testWidgets('the invited guest answers the site, and the answer is its own route', (t) async {
    final posted = <(String, Map<String, dynamic>)>[];
    liveGet = (p, q) async => wrap(roomState(me: '502', battle: liveBattle(state: 'pending')));
    livePost = (path, body) async {
      posted.add((path, body));
      return wrap({'battle': liveBattle()});
    };
    await openRoom(t, roomState(me: '502', battle: liveBattle(state: 'pending')));

    expect(find.byKey(const ValueKey('live_battle_invite')), findsOneWidget,
        reason: 'the guest sees the invitation and the seconds the site set');
    await t.tap(find.byKey(const ValueKey('live_battle_accept')));
    await t.pump();
    expect(posted.first.$1, 'live/battle-answer');
    expect(posted.first.$2, {'post_id': '367', 'accept': 1});
    await closeRoom(t);
  });
}
