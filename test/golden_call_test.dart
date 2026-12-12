import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/conversation/call_screen.dart';

Widget wrap(Widget child) => MaterialApp(theme: ThemeData.dark(), home: child);

void main() {
  testWidgets('incoming', (t) async {
    t.view.physicalSize = const Size(1080, 2100);
    t.view.devicePixelRatio = 2.5;
    addTearDown(t.view.reset);
    await t.pumpWidget(wrap(const CallScreen(
        peerName: 'Mahmoud Ali', peerAvatar: '', kind: CallKind.video, stage: CallStage.incoming)));
    await t.pump();
    await expectLater(find.byType(CallScreen), matchesGoldenFile('goldens/call_incoming.png'));
  });

  testWidgets('audio connected', (t) async {
    t.view.physicalSize = const Size(1080, 2100);
    t.view.devicePixelRatio = 2.5;
    addTearDown(t.view.reset);
    await t.pumpWidget(wrap(const CallScreen(
        peerName: 'Mahmoud Ali', peerAvatar: '', kind: CallKind.audio, stage: CallStage.connected)));
    await t.pump();
    await expectLater(find.byType(CallScreen), matchesGoldenFile('goldens/call_audio.png'));
  });
}
