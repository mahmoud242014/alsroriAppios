import 'dart:async';

import 'package:audioplayers/audioplayers.dart';

/// The audio backend behind a voice note, as this app needs it: open one clip, play, pause, seek.
///
/// It is an interface so the player's own behaviour (one toggle, scrubbing, the time line, and a
/// position that survives scrolling) can be tested without a network or a real decoder.
abstract class VoiceAudio {
  void Function(Duration duration)? onDuration;
  void Function(Duration position)? onPosition;
  void Function(bool playing)? onPlaying;
  void Function()? onComplete;

  /// Opens the clip and reports its real duration. Called once per clip.
  Future<void> open(String url);

  Future<void> play();

  Future<void> pause();

  Future<void> seek(Duration at);

  Future<void> dispose();
}

/// Builds the backend. A test replaces this with a fake.
VoiceAudio Function() createVoiceAudio = () => AudioPlayersVoice();

/// audioplayers, which the app already ships for call tones and gift sounds.
class AudioPlayersVoice implements VoiceAudio {
  AudioPlayersVoice() {
    _player.onDurationChanged.listen((d) => onDuration?.call(d));
    _player.onPositionChanged.listen((d) => onPosition?.call(d));
    _player.onPlayerStateChanged
        .listen((s) => onPlaying?.call(s == PlayerState.playing));
    _player.onPlayerComplete.listen((_) => onComplete?.call());
  }

  final AudioPlayer _player = AudioPlayer();

  @override
  void Function(Duration duration)? onDuration;
  @override
  void Function(Duration position)? onPosition;
  @override
  void Function(bool playing)? onPlaying;
  @override
  void Function()? onComplete;

  @override
  Future<void> open(String url) async {
    /* stop, not release: a finished voice note stays where it ended instead of rewinding, so the
       bubble still shows the position the person left it at */
    await _player.setReleaseMode(ReleaseMode.stop);
    await _player.setSourceUrl(url);
  }

  @override
  Future<void> play() => _player.resume();

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> seek(Duration at) => _player.seek(at);

  @override
  Future<void> dispose() => _player.dispose();
}
