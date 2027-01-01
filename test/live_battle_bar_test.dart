import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/live_battle_api.dart';
import 'package:alsrori_app/widgets/live_battle_bar.dart';

import 'support/app_fonts.dart';

LiveBattle battle({String state = 'live', int sa = 30, int sb = 10, int left = 42, String winner = ''}) =>
    LiveBattle(
      id: 12,
      state: state,
      inviteLeft: 30,
      secondsLeft: left,
      winner: winner,
      a: BattleSide(userId: '225', name: 'Test Host', score: sa, gifts: 3),
      b: BattleSide(userId: '226', name: 'Test Guest', score: sb, gifts: 1),
    );

Widget host(LiveBattle b) => MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(),
      home: Directionality(
        textDirection: ui.TextDirection.rtl,
        child: Scaffold(
          backgroundColor: const Color(0xFF14161A),
          body: Center(
            child: RepaintBoundary(
              key: const ValueKey('frame'),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: LiveBattleBar(battle: b),
              ),
            ),
          ),
        ),
      ),
    );

void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIconFont();
  });

  testWidgets('the bar shows both names, the clock, the score and the share', (t) async {
    t.view.physicalSize = const Size(780, 260);
    t.view.devicePixelRatio = 2.0;
    addTearDown(t.view.reset);
    await t.pumpWidget(host(battle()));
    await t.pump();

    expect(find.text('Test Host'), findsOneWidget);
    expect(find.text('Test Guest'), findsOneWidget);
    expect(find.byKey(const ValueKey('live_battle_clock')), findsOneWidget);
    expect(find.text('0:42'), findsOneWidget);

    final a = t.getRect(find.byKey(const ValueKey('live_battle_share_a')));
    final b = t.getRect(find.byKey(const ValueKey('live_battle_share_b')));
    /* 30 against 10 is three quarters of the bar */
    expect(a.width / (a.width + b.width), closeTo(0.75, 0.01));

    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('/downloads/battle_bar_live.png').writeAsBytes(bytes!.buffer.asUint8List());
    });
  });

  testWidgets('a pending invitation counts 30 seconds and says who it is waiting for', (t) async {
    await t.pumpWidget(host(battle(state: 'pending')));
    await t.pump();
    expect(find.text('30s'), findsOneWidget);
    expect(find.text('في انتظار موافقة الضيف'), findsOneWidget);
  });

  testWidgets('a finished battle names the winner with the score', (t) async {
    await t.pumpWidget(host(battle(state: 'done', winner: 'a')));
    await t.pump();
    expect(find.text('الفائز: Test Host — 30'), findsOneWidget);
  });

  testWidgets('a level battle splits the bar in half', (t) async {
    await t.pumpWidget(host(battle(sa: 0, sb: 0)));
    await t.pump();
    final a = t.getRect(find.byKey(const ValueKey('live_battle_share_a')));
    final b = t.getRect(find.byKey(const ValueKey('live_battle_share_b')));
    expect(a.width / (a.width + b.width), closeTo(0.5, 0.01));
  });
}
