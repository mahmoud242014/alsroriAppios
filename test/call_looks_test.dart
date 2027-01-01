import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/conversation/call_screen.dart';
import 'package:alsrori_app/utilities/call_engine.dart';

/* The four camera looks were in the engine and nowhere on the call screen, which is what he
   reported as "the filters are not there". This proves the chips are on the surface and that a tap
   reaches the camera, through the same call the live studio makes. */
void main() {
  testWidgets('the looks are on the call screen, and a tap changes the camera', (t) async {
    final engine = FakeCallEngine();
    await t.pumpWidget(MaterialApp(
      home: CallScreen(
        peerName: 'Test Peer',
        peerAvatar: '',
        kind: CallKind.video,
        stage: CallStage.connected,
        remoteBuilder: () => const ColoredBox(color: Colors.black),
        onLook: (look) async => engine.setLook(look),
      ),
    ));
    await t.pump();

    expect(find.byKey(const ValueKey('call_look_none')), findsOneWidget);
    expect(find.byKey(const ValueKey('call_look_soft')), findsOneWidget);
    expect(find.byKey(const ValueKey('call_look_strong')), findsOneWidget);
    expect(find.byKey(const ValueKey('call_look_bright')), findsOneWidget);

    await t.tap(find.byKey(const ValueKey('call_look_soft')));
    await t.pump();
    expect(engine.looks, ['soft']);

    await t.tap(find.byKey(const ValueKey('call_look_none')));
    await t.pump();
    expect(engine.looks, ['soft', '']);
  });

  testWidgets('an audio call shows no looks, because there is no camera', (t) async {
    await t.pumpWidget(MaterialApp(
      home: CallScreen(
        peerName: 'Test Peer',
        peerAvatar: '',
        kind: CallKind.audio,
        stage: CallStage.connected,
        onLook: (_) async {},
      ),
    ));
    await t.pump();
    expect(find.byKey(const ValueKey('call_look_soft')), findsNothing);
  });
}
