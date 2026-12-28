import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/conversation/call_screen.dart';
import 'package:alsrori_app/utilities/call_diagnostics.dart';

/// The panel that has to be reachable when a call carries nothing.
///
/// The screen said "connected" over silence because the site's call row was answered; these are
/// the numbers that tell the two apart, and they have to be on the phone and copyable, because
/// nobody is holding a console when a call fails.
void main() {
  testWidgets('every number a silent call needs is on the panel', (t) async {
    /* a phone-sized surface: the panel is drawn inside the call screen's column, and a short
       surface would measure the test harness rather than the screen */
    t.view.physicalSize = const Size(520, 1600);
    t.view.devicePixelRatio = 2.0;
    addTearDown(t.view.reset);
    callDiagStart(callId: 'c-77', room: '77', peer: '182', socketOpen: true);
    callDiagUpdate(
      offerSent: '21:40:02',
      answerReceived: '21:40:05',
      localCandidates: 9,
      remoteCandidates: 0,
      iceState: 'checking',
      connectionState: 'connecting',
      iceServers: 4,
      turnServers: 2,
      iceNote: 'ok: 4 servers, turn 2, ttl 86400s',
      selectedPair: '',
    );
    addTearDown(callDiagClear);

    await t.pumpWidget(MaterialApp(
      home: CallScreen(
        peerName: 'Nada Hany',
        peerAvatar: '',
        kind: CallKind.video,
        stage: CallStage.outgoing,
        onHangUp: () {},
      ),
    ));
    await t.pumpAndSettle();

    await t.tap(find.text('التفاصيل'));
    await t.pumpAndSettle();

    /* the decisive number: nothing arrived from the other side */
    expect(find.text('remote candidates'), findsOneWidget);
    expect(find.text('0'), findsWidgets);
    expect(find.text('9'), findsOneWidget);
    expect(find.text('checking'), findsOneWidget);
    expect(find.text('connecting'), findsOneWidget);
    expect(find.text('4 (turn: 2)'), findsOneWidget);
    expect(find.text('ok: 4 servers, turn 2, ttl 86400s'), findsOneWidget);
    expect(find.text('21:40:02'), findsOneWidget);
    expect(find.byKey(const ValueKey('call_diagnostics_copy')), findsOneWidget);

    final summary = callDiagnostic.value.summary;
    expect(summary.contains('cand 9/0'), isTrue, reason: 'the copy line carries both counts');
    expect(summary.contains('servers 4/turn 2'), isTrue);
  });
}
