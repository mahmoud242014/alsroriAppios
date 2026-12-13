import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/conversation/call_screen.dart';

import 'support/app_fonts.dart';

Widget wrap(Widget child) => MaterialApp(theme: ThemeData.dark(), home: child);

void main() {
  setUpAll(loadAppFonts);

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

  /* the screen the person actually sits in: the other side filling the window, their own picture
     in the corner, name and tick and timer above the buttons */
  testWidgets('video connected', (t) async {
    t.view.physicalSize = const Size(1080, 2100);
    t.view.devicePixelRatio = 2.5;
    addTearDown(t.view.reset);
    await t.pumpWidget(wrap(CallScreen(
      peerName: 'Mahmoud Ali',
      peerAvatar: '',
      peerVerified: true,
      kind: CallKind.video,
      stage: CallStage.connected,
      onGift: () {},
      remoteBuilder: () => Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF2B3A55), Color(0xFF7A4E63)],
          ),
        ),
        child: const Center(
            child: Text('peer', style: TextStyle(color: Colors.white70, fontSize: 40))),
      ),
      localBuilder: () => Container(
        color: const Color(0xFF3E6B4F),
        child: const Center(child: Text('me', style: TextStyle(color: Colors.white70))),
      ),
    )));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await expectLater(find.byType(CallScreen), matchesGoldenFile('goldens/call_video.png'));
  });
}
