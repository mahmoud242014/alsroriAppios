import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/user_provider.dart';
import 'money_sound.dart' show soundsOn;

/// The sound a gift makes on the stage. One file, the app's own: `assets/sounds/bubble.mp3`, the
/// only clip the app ships besides the money chime. The owner chose it for the first version; when
/// he sends per-gift clips this becomes a lookup by gift id and nothing else changes.
///
/// Replaceable in tests, where no audio platform exists.
Future<void> Function({required bool enabled, String url}) playGiftSound = _playGiftSound;

/// Whether the person hears app sounds at all, read from the same setting the rest of the app
/// uses. A widget with no provider above it (a test, a preview) hears the sound rather than
/// throwing over it.
bool giftSoundEnabled(BuildContext? context) {
  if (context == null) return true;
  try {
    return soundsOn(ProviderScope.containerOf(context, listen: false).read(userProvider));
  } catch (_) {
    return true;
  }
}

Future<void> _playGiftSound({required bool enabled, String url = ''}) async {
  if (!enabled) return;
  final p = AudioPlayer();
  try {
    /* iOS was the phone with no sound: `ambient` is the one category the ringer switch silences,
       and a call or a broadcast has the session in play-and-record already, so a clip that asks
       for its own session gets none. `playback` with mixWithOthers plays over the call instead of
       taking it away. Android keeps notification usage and no audio focus, so the stream is not
       interrupted either. */
    await p.setAudioContext(AudioContext(
      android: const AudioContextAndroid(
        usageType: AndroidUsageType.notificationEvent,
        audioFocus: AndroidAudioFocus.none,
        contentType: AndroidContentType.sonification,
      ),
      /* play-and-record, the same category a call or a broadcast already holds: asking for
         `playback` would take the session away from the live microphone, which is a gift sound
         that costs the call its voice. mixWithOthers lets it play over what is already running,
         and defaultToSpeaker keeps it out of the earpiece. */
      iOS: AudioContextIOS(
          category: AVAudioSessionCategory.playAndRecord,
          options: const {
            AVAudioSessionOptions.mixWithOthers,
            AVAudioSessionOptions.defaultToSpeaker,
          }),
    ));
    await p.setReleaseMode(ReleaseMode.stop);
    /* the gift's own clip from its row (`/includes/assets/sounds/<name>.mp3`), and the app's one
       clip only when the row names none */
    if (url.isNotEmpty) {
      await p.play(UrlSource(url));
    } else {
      await p.play(AssetSource('sounds/bubble.mp3'));
    }
  } catch (_) {
    /* a device that cannot play it must never disturb the room */
  }
  Future<void>.delayed(const Duration(seconds: 2), () => p.dispose());
}
