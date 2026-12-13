import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/utilities/live_api.dart';
import 'package:alsrori_app/utilities/live_engine.dart';
import 'package:alsrori_app/utilities/live_site.dart';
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
const String _audienceUid = String.fromEnvironment('LIVE_AUDIENCE_UID');
const String _audienceToken = String.fromEnvironment('LIVE_AUDIENCE_TOKEN');
const String _sessionToken = String.fromEnvironment('LIVE_SESSION_TOKEN');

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

    /* the site's own view of the room: ready, then a ping that claims a frame. This is the half
       whose absence made a real publish invisible - the host was broadcasting into a channel the
       site had never been told about. */
    if (_sessionToken.isNotEmpty) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('x-auth-token', _sessionToken);
      final ready = await liveReady(_postId);
      debugPrint('publish: site ready=$ready');
      expect(ready, isTrue,
          reason: 'the site has to mark the room ready, or nobody can find it');
      final pinged = await livePing(_postId, frames: true);
      debugPrint('publish: site ping=$pinged');
      expect(pinged, isTrue, reason: 'the frame ping is what moves last_frame');
      final nonce = await liveNonce();
      debugPrint('publish: nonce length ${nonce.length}');
      expect(nonce, isNotEmpty, reason: 'no nonce means no write ever leaves the app');
    }

    /* the receive half, when the site minted a second token: a different uid joins as audience and
       has to see the host's picture. The transport and the product, both, or neither counts. */
    if (_audienceToken.isNotEmpty) {
      final viewer = await createLiveEngine();
      await viewer.join(
        credentials: LiveCredentials(
          postId: _postId,
          channel: _channel,
          uid: _audienceUid,
          token: _audienceToken,
          appId: _appId,
          title: 'publish proof audience',
        ),
        host: false,
      );
      var seen = false;
      for (var i = 0; i < 50 && !seen; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 400));
        await tester.pump();
        seen = viewer.remotePresent.value && viewer.streamAspect.value != null;
      }
      debugPrint('publish: audience remote=${viewer.remotePresent.value} '
          'aspect=${viewer.streamAspect.value}');
      expect(viewer.remotePresent.value, isTrue, reason: 'the audience has to see the host arrive');
      final aspect = viewer.streamAspect.value;
      expect(aspect, isNotNull, reason: 'a real video size is the picture having arrived');
      expect(aspect!, greaterThan(0.2), reason: 'a portrait or landscape frame, not a placeholder');
      expect(aspect, lessThan(5.0), reason: 'a portrait or landscape frame, not a placeholder');

      final remote = await viewer.captureCover(uid: int.tryParse(_uid) ?? 0);
      debugPrint('publish: remote snapshot base64 length ${remote.length}');
      /* a black frame compresses to almost nothing; a real picture does not */
      expect(remote.length, greaterThan(8000),
          reason: 'the host frame the audience received is not a black rectangle');

      await viewer.leave();
      await viewer.dispose();
    }

    await engine.leave();
    await engine.dispose();
  });
}
