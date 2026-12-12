# Real time calls and Live: what is missing

The app has no audio or video engine. That one dependency is the only thing
between the screens below and a working call.

## What already exists

- `lib/screens/conversation/call_screen.dart` draws the whole call: ringing out,
  ringing in, connected, ended, audio with no video surface, video with a
  draggable corner preview, controls that hide on tap, minimise to a floating bar.
  It takes the remote and local video as injected builders, so the engine plugs
  in without changing the layout.
- `lib/utilities/live_api.dart` speaks all twelve Live routes and parses the
  join answer into app id, channel, uid and token.
- `lib/screens/feed/live_room_screen.dart` and `live_host_screen.dart` use the
  same injected surface and take the stream's own aspect ratio.

## What it needs

1. The Agora engine package (`agora_rtc_engine`) in `pubspec.yaml`. It brings
   native libraries per ABI, so the release APK grows; the size has to be
   measured on the first build that includes it, not estimated.
2. R8 keep rules for the engine. There is no `android/app/proguard-rules.pro`
   today and minify is off, so nothing breaks now, but the moment minify is
   turned on the engine needs its keep rules or calls fail only in release.
3. A device to test on. One phone can prove ringing and the layout; a real call
   needs two, and the app cannot reach a device from here.

## What it does not need

No secret in the app. The site's join answer already carries the app id, channel,
uid and token, so the app certificate stays on the server where it belongs.
Nothing in the client has to generate or hold a token.

For Live specifically: /live/join always returned app_id, but /live/room returned
the room state without it until the site added it to the controller on 12 Dec. So
the room screen can now join with what the site sends. That is unverified on the
authenticated path - nobody has called it with an app key yet - so the first
signed-in room is where it gets confirmed, and a room answer without app_id is a
site gap, not an app one.

## What unblocks it

A push, a build run, the APK on a phone, and a second phone to call. The push
needs the repository token in the vault. The engine choice and the size it adds
are the only decisions left, and both show up on that first build.
