import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/call_engine.dart';

/* The call screen is built before anyone joins. The remote canvas was therefore built for uid 0,
   and a peer who joined afterwards showed a black window on a connected call. This proves the
   canvas is rebuilt for the uid that actually joined, with no other rebuild of the screen. */
void main() {
  testWidgets('the canvas is built for the uid that joined, after the screen was built', (t) async {
    final built = <int>[];
    AgoraCallEngine.debugRemoteBuilder = (uid) {
      built.add(uid);
      return Text('canvas:$uid', textDirection: TextDirection.ltr);
    };
    addTearDown(() => AgoraCallEngine.debugRemoteBuilder = null);

    final engine = AgoraCallEngine(debugVideo: true);
    await t.pumpWidget(MaterialApp(
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Builder(builder: (_) => engine.remoteView() ?? const SizedBox.shrink()),
      ),
    ));
    /* nothing is drawn before the peer arrives, and no canvas was built for uid 0 */
    expect(built, isEmpty);
    expect(find.textContaining('canvas:'), findsNothing);

    /* the peer joins the way the SDK reports it */
    engine.debugPeerJoined(4242);
    await t.pump();

    expect(find.text('canvas:4242'), findsOneWidget);
    expect(built, [4242]);
    /* the panel carries the uid the canvas was built with and the peer's uid side by side, which
       is what a screenshot from the phone is read against */
    expect(engine.diagnostics, contains('peer=4242'));
    expect(engine.diagnostics, contains('canvas uid=4242'));

    /* and they leave: the canvas goes with them */
    engine.debugPeerLeft(4242);
    await t.pump();
    expect(find.textContaining('canvas:'), findsNothing);
  });
}
