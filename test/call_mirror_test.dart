import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/call_engine.dart';

/// His preview is a mirror, the picture the other person receives is not. Both are stated rather
/// than left to the SDK's default, which is what put a flipped picture on the far end.
void main() {
  test('the local preview is mirrored and the remote view is not', () {
    final e = AgoraCallEngine();
    expect(e.localCanvas().mirrorMode!.name, 'videoMirrorModeEnabled');
    expect(e.localCanvas().uid, 0);
    expect(e.remoteCanvas(1234).mirrorMode!.name, 'videoMirrorModeDisabled');
    expect(e.remoteCanvas(1234).uid, 1234);
  });
}
