import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/conversation/call_screen.dart';
import 'package:alsrori_app/utilities/call_filters.dart';
import 'package:alsrori_app/widgets/family_badge.dart' show VerifiedMarks;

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

  /* ---- the video surface the site draws: the peer fills the window, the person's own picture
     sits in a small window they can drag, and tapping it swaps the two ---- */

  Widget videoCall({bool verified = false, VoidCallback? onGift}) => CallScreen(
        peerName: 'Sara',
        peerAvatar: '',
        peerVerified: verified,
        kind: CallKind.video,
        stage: CallStage.connected,
        onGift: onGift,
        remoteBuilder: () => Container(key: const ValueKey('remote-pic'), color: const Color(0xFF123456)),
        localBuilder: () => Container(key: const ValueKey('local-pic'), color: const Color(0xFF654321)),
      );

  void phone(WidgetTester t, {Size size = const Size(360, 780)}) {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
  }

  testWidgets('the small window snaps to the corner it was dragged to and stays off the controls',
      (t) async {
    phone(t);
    await t.pumpWidget(wrap(videoCall()));
    await t.pump();

    final pip = find.byKey(const ValueKey('call_local_preview'));
    final bottom = find.byKey(const ValueKey('call_bottom'));
    expect(pip, findsOneWidget);
    expect(bottom, findsOneWidget);
    final before = t.getRect(pip);
    final bottomRect = t.getRect(bottom);
    expect(before.bottom, lessThanOrEqualTo(bottomRect.top),
        reason: 'the window starts above the name and the buttons');

    /* a long drag down and to the left: released near the bottom-left corner it snaps there */
    await t.drag(pip, const Offset(-200, 400));
    await t.pumpAndSettle();

    final after = t.getRect(pip);
    expect(after.left, closeTo(8, 1.5), reason: 'snapped to the left edge');
    expect(after.bottom, lessThanOrEqualTo(t.getRect(bottom).top + 0.5),
        reason: 'the buttons stay reachable: the window can never sit over them');
    expect(after.top, greaterThan(before.top + 100), reason: 'it followed the finger down');
  });

  testWidgets('a small drag under the tap threshold does not move the window', (t) async {
    phone(t);
    await t.pumpWidget(wrap(videoCall()));
    await t.pump();
    final pip = find.byKey(const ValueKey('call_local_preview'));
    final before = t.getRect(pip);
    await t.drag(pip, const Offset(3, 3));
    await t.pumpAndSettle();
    expect(t.getRect(pip), before, reason: 'reaching for a tap must not nudge the window');
  });

  testWidgets('tapping the small window swaps the two pictures', (t) async {
    phone(t);
    await t.pumpWidget(wrap(videoCall()));
    await t.pump();

    expect(
        find.descendant(
            of: find.byKey(const ValueKey('call_remote')), matching: find.byKey(const ValueKey('remote-pic'))),
        findsOneWidget);
    expect(
        find.descendant(
            of: find.byKey(const ValueKey('call_local_preview')), matching: find.byKey(const ValueKey('local-pic'))),
        findsOneWidget);

    await t.tap(find.byKey(const ValueKey('call_local_preview')));
    await t.pump();

    expect(
        find.descendant(
            of: find.byKey(const ValueKey('call_remote')), matching: find.byKey(const ValueKey('local-pic'))),
        findsOneWidget,
        reason: 'the person is now filling the screen');
    expect(
        find.descendant(
            of: find.byKey(const ValueKey('call_local_preview')), matching: find.byKey(const ValueKey('remote-pic'))),
        findsOneWidget,
        reason: 'and the other person is in the small window');
  });

  testWidgets('the gift button opens the app\'s own gifts, and the tick shows for a verified person',
      (t) async {
    phone(t);
    var gifted = 0;
    await t.pumpWidget(wrap(videoCall(verified: true, onGift: () => gifted++)));
    await t.pump();

    expect(find.byType(VerifiedMarks), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('call_gift')));
    await t.pump();
    expect(gifted, 1);

    await t.pumpWidget(wrap(videoCall()));
    await t.pump();
    expect(find.byType(VerifiedMarks), findsNothing, reason: 'no tick when nobody said they are verified');
    expect(find.byKey(const ValueKey('call_gift')), findsNothing,
        reason: 'no gift button without a way to send one');
  });

  testWidgets('the controls fit across a narrow phone without overflowing', (t) async {
    phone(t, size: const Size(320, 640));
    await t.pumpWidget(wrap(videoCall(onGift: () {})));
    await t.pump();
    for (final key in ['call_mute', 'call_camera', 'call_speaker', 'call_gift', 'call_end']) {
      expect(find.byKey(ValueKey(key)), findsOneWidget, reason: key);
    }
    expect(t.takeException(), isNull, reason: 'six round buttons fit one row');
  });

  Widget filterCall({
    required ValueListenable<bool> ready,
    ValueChanged<CallLook>? onLook,
    CallKind kind = CallKind.video,
    bool cameraOn = true,
  }) =>
      CallScreen(
        peerName: 'Sara',
        peerAvatar: '',
        kind: kind,
        stage: CallStage.connected,
        initialCameraOn: cameraOn,
        filterReady: ready,
        onLook: onLook,
        remoteBuilder: () => Container(color: const Color(0xFF123456)),
        localBuilder: () => Container(color: const Color(0xFF654321)),
      );

  testWidgets('no filter row without both a ready picture and a look to pick',
      (t) async {
    phone(t);
    /* a preview that reports frames, but nobody to tell about a choice */
    final ready = ValueNotifier<bool>(true);
    addTearDown(ready.dispose);
    await t.pumpWidget(wrap(filterCall(ready: ready)));
    await t.pump();
    expect(find.byKey(const ValueKey('call_filters')), findsNothing,
        reason: 'no chip without a look to pick');
    await t.pumpWidget(const SizedBox.shrink());

    /* a choice, but the pipeline has not put a frame on the wire yet */
    final cold = ValueNotifier<bool>(false);
    addTearDown(cold.dispose);
    await t.pumpWidget(wrap(filterCall(ready: cold, onLook: (_) {})));
    await t.pump();
    expect(find.byKey(const ValueKey('call_filters')), findsNothing,
        reason: 'no chips until a filtered frame has gone out');
    await t.pumpWidget(const SizedBox.shrink());

    /* a voice call has no picture to filter */
    final voice = ValueNotifier<bool>(true);
    addTearDown(voice.dispose);
    var picked = 0;
    await t.pumpWidget(wrap(filterCall(
        ready: voice, onLook: (_) => picked++, kind: CallKind.audio)));
    await t.pump();
    expect(find.byKey(const ValueKey('call_filters')), findsNothing);
    expect(picked, 0);
  });

  testWidgets('the chips follow the camera: gone with it, back with it',
      (t) async {
    phone(t);
    final ready = ValueNotifier<bool>(true);
    addTearDown(ready.dispose);
    await t.pumpWidget(wrap(filterCall(ready: ready, onLook: (_) {})));
    await t.pump();
    expect(find.byKey(const ValueKey('call_filters')), findsOneWidget);

    await t.tap(find.byKey(const ValueKey('call_camera')));
    await t.pump();
    expect(find.byKey(const ValueKey('call_filters')), findsNothing,
        reason: 'no camera, no chips');

    await t.tap(find.byKey(const ValueKey('call_camera')));
    await t.pump();
    expect(find.byKey(const ValueKey('call_filters')), findsOneWidget,
        reason: 'the chips come back with the camera');
  });
}
