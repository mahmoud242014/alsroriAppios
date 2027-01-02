import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/call_engine.dart';

/// No mirror anywhere: his own preview and the picture the other person receives are both stated rather
/// than left to the SDK's default, which is what put a flipped picture on the far end.
void main() {
  test('neither the local preview nor the remote view is mirrored', () {
    final e = AgoraCallEngine();
    expect(e.localCanvas().mirrorMode!.name, 'videoMirrorModeDisabled');
    expect(e.localCanvas().uid, 0);
    expect(e.remoteCanvas(1234).mirrorMode!.name, 'videoMirrorModeDisabled');
    expect(e.remoteCanvas(1234).uid, 1234);
  });
}
