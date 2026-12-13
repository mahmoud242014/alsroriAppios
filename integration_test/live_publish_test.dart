import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/utilities/live_api.dart';
import 'package:alsrori_app/utilities/live_engine.dart';
import 'package:alsrori_app/utilities/live_site.dart';
import 'package:alsrori_app/widgets/live_camera_preview.dart';

/// Does the studio put a frame on a real channel, and does the site know the room exists?
///
/// Two things have to be true before a live room in this app is worth anything to a member:
/// the host's picture has to be in the channel, and the site has to have been told the room is
/// ready and still receiving frames. The first without the second is a room that looks live to its
/// host and cannot be found by anyone else - which is exactly what happened: the emulator
/// published, and the site read the room as ready 0 with no frames and no host.
///
/// So this run starts a real room as the signed-in host (the app mints it, as a host does), opens
/// the studio's camera, hands it to the channel, publishes, takes a snapshot back out of the
/// engine, and then calls the site's own ready and ping. A non-empty session token is what makes
/// the site calls possible; without one the run still proves the publish.
const String _appId = String.fromEnvironment('LIVE_APP_ID');
const String _channel = String.fromEnvironment('LIVE_CHANNEL');
const String _token = String.fromEnvironment('LIVE_TOKEN');
const String _uid = String.fromEnvironment('LIVE_UID');
const String _postId = String.fromEnvironment('LIVE_POST_ID', defaultValue: '0');
const String _sessionToken = String.fromEnvironment('LIVE_SESSION_TOKEN');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the studio publishes a frame into a real channel, and the site sees the room',
      (tester) async {
    var channel = _channel;
    var appId = _appId;
    var uid = _uid;
    var token = _token;
    var postId = _postId;

    if (_sessionToken.isNotEmpty) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('x-auth-token', _sessionToken);
      if (channel.isEmpty) {
        /* the app mints its own room, exactly as a real host does */
        final started = await liveStart(title: 'app publish proof');
        debugPrint('publish: site start -> post ${started?.postId} channel ${started?.channel} '
            'uid ${started?.uid} reused ${started?.reused}');
        expect(started, isNotNull, reason: 'the site has to give the host a room');
        channel = started!.channel;
        appId = started.appId;
        uid = started.uid;
        token = started.token;
        postId = started.postId;
      }
    }

    expect(channel, isNotEmpty, reason: 'a channel to publish into');
    expect(appId, isNotEmpty, reason: 'the app id for that channel');
    expect(token, isNotEmpty, reason: 'a token for that channel');
    expect(uid, isNotEmpty, reason: 'the uid the token was minted for');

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
      postId: postId,
      channel: channel,
      uid: uid,
      token: token,
      appId: appId,
      title: 'publish proof',
    );
    expect(credentials.isUsable, isTrue);

    final engine = await createLiveEngine();
    final startedAt = DateTime.now();
    await engine.join(credentials: credentials, host: true);
    debugPrint('publish: join returned after ${DateTime.now().difference(startedAt).inMilliseconds}ms');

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

    /* the site's own view of the room: ready, then a ping that claims a frame. This is the half
       whose absence made a real publish invisible. */
    if (_sessionToken.isNotEmpty) {
      final nonce = await liveNonce();
      debugPrint('publish: nonce length ${nonce.length}');
      final ready = await liveReady(postId);
      debugPrint('publish: site ready=$ready post=$postId');
      expect(ready, isTrue, reason: 'the site has to mark the room ready, or nobody can find it');
      final pinged = await livePing(postId, frames: true);
      debugPrint('publish: site ping=$pinged');
      expect(pinged, isTrue, reason: 'the frame ping is what moves last_frame');
    }

    /* hold the room up for ninety seconds after it is ready, because the site samples rooms on
       its own cadence: a seven-second ready window is real but nobody can read it, and the end
       action resets the flag. A ping inside the window keeps last_frame moving while they look. */
    if (_sessionToken.isNotEmpty) {
      for (var i = 0; i < 9; i++) {
        await Future<void>.delayed(const Duration(seconds: 10));
        /* every thirty seconds, so a sampler running every five never reads a stale frame */
        if ((i + 1) % 3 == 0) {
          final held = await livePing(postId, frames: true);
          debugPrint('publish: hold ping at ${(i + 1) * 10}s -> $held');
        }
        await tester.pump();
      }
      debugPrint('publish: held 90s with the room ready, post=$postId');
    }

    await engine.leave();
    await engine.dispose();

    /* and the room is closed by the app that opened it */
    if (_sessionToken.isNotEmpty && postId.isNotEmpty) {
      final ended = await liveEnd(postId);
      debugPrint('publish: site end=$ended post=$postId');
    }
  });
}
