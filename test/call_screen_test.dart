import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/conversation/call_screen.dart';

Widget wrap(Widget child) => MaterialApp(home: child);

void main() {
  testWidgets('an incoming call offers exactly two large controls, accept and decline', (t) async {
    var accepted = false, declined = false;
    await t.pumpWidget(wrap(CallScreen(
      peerName: 'Mahmoud Ali',
      peerAvatar: '',
      stage: CallStage.incoming,
      onAccept: () => accepted = true,
      onDecline: () => declined = true,
    )));
    await t.pump();
    expect(find.byKey(const ValueKey('call_accept')), findsOneWidget);
    expect(find.byKey(const ValueKey('call_decline')), findsOneWidget);
    expect(find.text('Mahmoud Ali'), findsOneWidget);
    expect(find.textContaining('Incoming'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('call_accept')));
    expect(accepted, isTrue);
    expect(declined, isFalse);
  });

  testWidgets('an audio call has no video surface at all, only the person and the controls', (t) async {
    await t.pumpWidget(wrap(const CallScreen(
      peerName: 'Sara',
      peerAvatar: '',
      kind: CallKind.audio,
      stage: CallStage.connected,
    )));
    await t.pump();
    expect(find.byKey(const ValueKey('call_remote')), findsNothing);
    expect(find.byKey(const ValueKey('call_local_preview')), findsNothing);
    expect(find.byKey(const ValueKey('call_avatar')), findsOneWidget);
    expect(find.byKey(const ValueKey('call_mute')), findsOneWidget);
    expect(find.byKey(const ValueKey('call_speaker')), findsOneWidget);
    expect(find.byKey(const ValueKey('call_end')), findsOneWidget);
  });

  testWidgets('the camera control turns an audio call into a video call with a corner preview', (t) async {
    var cameraOn = false;
    await t.pumpWidget(wrap(CallScreen(
      peerName: 'Sara',
      peerAvatar: '',
      stage: CallStage.connected,
      onCamera: (on) => cameraOn = on,
      remoteBuilder: () => Container(color: const Color(0xFF123456)),
      localBuilder: () => Container(color: const Color(0xFF654321)),
    )));
    await t.pump();
    expect(find.byKey(const ValueKey('call_remote')), findsNothing);
    await t.tap(find.byKey(const ValueKey('call_camera')));
    await t.pump();
    expect(cameraOn, isTrue);
    expect(find.byKey(const ValueKey('call_remote')), findsOneWidget);
    expect(find.byKey(const ValueKey('call_local_preview')), findsOneWidget);
    // the camera is on, so the flip control appears
    expect(find.byKey(const ValueKey('call_flip')), findsOneWidget);
  });

  testWidgets('tapping a video call hides the controls and brings them back', (t) async {
    await t.pumpWidget(wrap(const CallScreen(
      peerName: 'Sara',
      peerAvatar: '',
      kind: CallKind.video,
      stage: CallStage.connected,
    )));
    await t.pump();
    expect(find.byKey(const ValueKey('call_end')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('call_remote')));
    await t.pump();
    expect(find.byKey(const ValueKey('call_end')), findsNothing);
    await t.tap(find.byKey(const ValueKey('call_remote')));
    await t.pump();
    expect(find.byKey(const ValueKey('call_end')), findsOneWidget);
  });

  testWidgets('the timer runs only once connected, and an ended call says so', (t) async {
    await t.pumpWidget(wrap(const CallScreen(
      peerName: 'Sara',
      peerAvatar: '',
      stage: CallStage.connected,
    )));
    await t.pump();
    expect(find.text('00:00'), findsOneWidget);
    await t.pump(const Duration(seconds: 3));
    expect(find.text('00:03'), findsOneWidget);
    await t.pumpWidget(wrap(const CallScreen(
      peerName: 'Sara',
      peerAvatar: '',
      stage: CallStage.ended,
    )));
    await t.pump();
    expect(find.text('Call ended'), findsOneWidget);
    expect(find.byKey(const ValueKey('call_close')), findsOneWidget);
  });
}
