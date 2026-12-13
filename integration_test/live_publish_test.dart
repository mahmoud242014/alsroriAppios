import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'package:alsrori_app/utilities/live_api.dart';
import 'package:alsrori_app/utilities/live_engine.dart';
import 'package:alsrori_app/widgets/live_camera_preview.dart';

/// Does the studio actually put a frame on a channel?
///
/// The camera proof next door shows the camera opens and hands over. That is the half that failed
/// him, but it is not the promise: the promise was a live room, and a room is only live when the
/// host's picture is in the channel. So this joins a real channel as its broadcaster, with a token
/// the site minted for that room and that uid, publishes from a real camera on a real Android
/// runtime, and then asks the engine for a snapshot of its own published picture. A snapshot that
/// comes back is a frame the engine rendered and put on the wire.
///
/// Nothing here signs in as anybody: the channel, app id, uid and token arrive as `--dart-define`
/// values from the dispatch, so no credential is in the repository and no account is touched.
const String _appId = String.fromEnvironment('LIVE_APP_ID');
const String _channel = String.fromEnvironment('LIVE_CHANNEL');
const String _token = String.fromEnvironment('LIVE_TOKEN');
const String _uid = String.fromEnvironment('LIVE_UID');
const String _postId = String.fromEnvironment('LIVE_POST_ID', defaultValue: '0');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the studio publishes a frame into a real channel', (tester) async {
    expect(_appId, isNotEmpty, reason: 'the room values come from the dispatch');
    expect(_channel, isNotEmpty, reason: 'the room values come from the dispatch');
    expect(_token, isNotEmpty, reason: 'the room values come from the dispatch');
    expect(_uid, isNotEmpty, reason: 'the room values come from the dispatch');

    /* the studio's own camera first, because the handover is part of the thing being proven */
    final key = GlobalKey<LiveCameraPreviewState>();
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: LiveCameraPreview(key: key))));
    var opened = false;
    for (var i = 0; i < 60 && !opened; i++) {
      await tester.pump(const Duration(milliseconds: 200));
      await Future<void>.delayed(const Duration(milliseconds: 200));
      opened = find.byType(CameraPreview).evaluate().isNotEmpty;
    }
    expect(opened, isTrue, reason: 'the camera has to open before a channel can own it');
    await key.currentState!.release();
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: SizedBox.shrink())));
    await tester.pump();

    final credentials = LiveCredentials(
      postId: _postId,
      channel: _channel,
      uid: _uid,
      token: _token,
      appId: _appId,
      title: 'publish proof',
    );
    expect(credentials.isUsable, isTrue);

    final engine = await createLiveEngine();
    final started = DateTime.now();
    await engine.join(credentials: credentials, host: true);
    debugPrint('publish: join returned after ${DateTime.now().difference(started).inMilliseconds}ms');

    /* let the channel carry frames before asking for one back */
    for (var i = 0; i < 25; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 400));
      await tester.pump();
    }

    final local = engine.localView(key: const ValueKey('proof_local'));
    expect(local, isNotNull, reason: 'a broadcaster has a local view');
    await tester.pump();

    final cover = await engine.captureCover();
    debugPrint('publish: snapshot base64 length ${cover.length}');
    expect(cover.isNotEmpty, isTrue,
        reason: 'a frame the engine can snapshot is a frame it is publishing');

    await engine.leave();
    await engine.dispose();
  });
}
