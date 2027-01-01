import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/widgets/live_battle_invite.dart';

Widget host({int seconds = 30, VoidCallback? accept, VoidCallback? decline}) => MaterialApp(
      theme: ThemeData.dark(),
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          body: Center(
            child: LiveBattleInvite(
              hostName: 'Test Host',
              secondsLeft: seconds,
              onAccept: accept ?? () {},
              onDecline: decline ?? () {},
            ),
          ),
        ),
      ),
    );

void main() {
  testWidgets('the guest sees who asked and how long is left', (t) async {
    await t.pumpWidget(host(seconds: 27));
    await t.pump();
    expect(find.text('Test Host دعاك لجولة'), findsOneWidget);
    expect(find.text('27s'), findsOneWidget);
    expect(find.text('قبول'), findsOneWidget);
    expect(find.text('رفض'), findsOneWidget);
  });

  testWidgets('accept and decline each reach their own callback', (t) async {
    var accepted = 0, declined = 0;
    await t.pumpWidget(host(accept: () => accepted++, decline: () => declined++));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('live_battle_accept')));
    await t.tap(find.byKey(const ValueKey('live_battle_decline')));
    expect(accepted, 1);
    expect(declined, 1);
  });
}
