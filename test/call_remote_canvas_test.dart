import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/utilities/call_engine.dart';

/* The defect this guards: the peer joins after the call screen is already built, and the remote
   canvas was built for uid 0, so a connected call showed a black window. The panel has to carry
   the uid the canvas was built with, next to the uid the join reported, so a screenshot answers it. */
void main() {
  test('the panel names the canvas uid separately from the joined uid', () {
    final e = AgoraCallEngine();
    expect(e.diagnostics, contains('canvas uid='));
    expect(e.diagnostics, contains('peer='));
  });

  test('an audio call draws no remote view', () {
    final e = AgoraCallEngine();
    expect(e.remoteView(), isNull);
  });
}
