import 'dart:convert';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';

import '../assets/money_sent_sound.dart';

/// The chime that confirms money left the wallet. Replaceable in tests, where no audio
/// platform exists. It is only ever called on a confirmed success: a failure, a refusal or
/// an unknown outcome stays silent.
Future<void> Function({required bool enabled}) playMoneySent = _playMoneySent;

/// The chime's bytes, decoded once from the constant that travels with the source.
final List<int> moneySentSoundBytes = base64Decode(moneySentSoundBase64);

/// The chime as a file the player can open. It is written once into the app's temporary
/// directory, so nothing is decoded or written on every transfer.
Future<File> moneySentSoundFile() async {
  final f = File('${Directory.systemTemp.path}/alsrori_money_sent.mp3');
  if (!await f.exists() || await f.length() != moneySentSoundBytes.length) {
    await f.writeAsBytes(moneySentSoundBytes, flush: true);
  }
  return f;
}

/// Whether the person hears app sounds at all, from the app's own sound setting. A setting
/// the site did not send counts as on, the way the rest of the app treats a missing flag.
bool soundsOn(Map<String, dynamic>? user) {
  final v = user?['chat_sound'];
  return !(v == false || v == 0 || v == '0');
}

Future<void> _playMoneySent({required bool enabled}) async {
  if (!enabled) return;
  final p = AudioPlayer();
  try {
    /* ambient keeps the phone's silent switch in charge on iOS; notification usage on
       Android so the chime does not take audio focus away from anything */
    await p.setAudioContext(AudioContext(
      android: const AudioContextAndroid(
        usageType: AndroidUsageType.notificationEvent,
        audioFocus: AndroidAudioFocus.none,
        contentType: AndroidContentType.sonification,
      ),
      iOS: AudioContextIOS(category: AVAudioSessionCategory.ambient, options: const {}),
    ));
    await p.setReleaseMode(ReleaseMode.stop);
    final f = await moneySentSoundFile();
    await p.play(DeviceFileSource(f.path));
  } catch (_) {
    /* a device that cannot play it must never affect the transfer result */
  }
  /* the clip is 1.05s; release the player afterwards instead of holding a handle */
  Future<void>.delayed(const Duration(seconds: 2), () => p.dispose());
}
