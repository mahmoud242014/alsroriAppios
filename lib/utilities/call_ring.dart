import 'dart:convert';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';

import '../assets/call_ring_sound.dart';

/// The ring for an incoming call.
///
/// One player, started when the incoming screen appears and stopped the moment the call is
/// answered, declined, cancelled or leaves the screen. Replaceable in tests, where no audio
/// platform exists. A ring is not a chat sound: it plays whatever the chat sound setting says,
/// and on iOS the ambient context leaves the hardware silent switch in charge.
Future<void> Function() startCallRing = _start;
Future<void> Function() stopCallRing = _stop;

AudioPlayer? _player;
bool _ringing = false;

final List<int> callRingSoundBytes = base64Decode(callRingSoundBase64);

/// The ring as a file the player can open, written once into the temporary directory.
Future<File> callRingSoundFile() async {
  final f = File('${Directory.systemTemp.path}/alsrori_call_ring.wav');
  if (!await f.exists() || await f.length() != callRingSoundBytes.length) {
    await f.writeAsBytes(callRingSoundBytes, flush: true);
  }
  return f;
}

Future<void> _start() async {
  if (_ringing) return;
  _ringing = true;
  try {
    final player = AudioPlayer();
    _player = player;
    await player.setReleaseMode(ReleaseMode.loop);
    await player.setSourceDeviceFile((await callRingSoundFile()).path);
    await player.resume();
  } catch (_) {
    /* a phone that cannot play a sound still has to ring on screen */
    _ringing = false;
  }
}

Future<void> _stop() async {
  _ringing = false;
  final player = _player;
  _player = null;
  if (player == null) return;
  try {
    await player.stop();
    await player.dispose();
  } catch (_) {
    /* nothing to undo */
  }
}
