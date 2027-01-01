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
Future<void> Function({required bool enabled}) playGiftSound = _playGiftSound;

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

Future<void> _playGiftSound({required bool enabled}) async {
  if (!enabled) return;
  final p = AudioPlayer();
  try {
    /* ambient keeps the phone's silent switch in charge on iOS, and notification usage on Android
       so a gift does not take audio focus from the stream */
    await p.setAudioContext(AudioContext(
      android: const AudioContextAndroid(
        usageType: AndroidUsageType.notificationEvent,
        audioFocus: AndroidAudioFocus.none,
        contentType: AndroidContentType.sonification,
      ),
      iOS: AudioContextIOS(category: AVAudioSessionCategory.ambient, options: const {}),
    ));
    await p.setReleaseMode(ReleaseMode.stop);
    await p.play(AssetSource('sounds/bubble.mp3'));
  } catch (_) {
    /* a device that cannot play it must never disturb the room */
  }
  Future<void>.delayed(const Duration(seconds: 2), () => p.dispose());
}
