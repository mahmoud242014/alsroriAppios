import 'dart:async';

import 'package:flutter/foundation.dart';

import 'voice_playback.dart';

/// One voice note, as the chat knows it: its real duration, where the person is in it, and whether
/// it is playing.
///
/// The clip lives in [VoiceClips], not in the bubble, so scrolling a long conversation away and back
/// finds the same position and the same playing state instead of starting over.
class VoiceClip extends ChangeNotifier {
  VoiceClip(this.url, {VoiceAudio? audio}) : _audio = audio ?? createVoiceAudio() {
    _audio
      ..onDuration = _heardDuration
      ..onPosition = _heardPosition
      ..onPlaying = _heardPlaying
      ..onComplete = _finished;
  }

  final String url;
  final VoiceAudio _audio;

  Duration _duration = Duration.zero;
  Duration _position = Duration.zero;
  bool _playing = false;
  bool _ready = false;
  bool _failed = false;
  bool _completed = false;
  bool _disposed = false;
  Future<void>? _opening;

  /// The clip's real length, from the audio itself. Zero until it is known.
  Duration get duration => _duration;

  Duration get position => _position;

  bool get playing => _playing;

  bool get ready => _ready;

  bool get failed => _failed;

  /// How far through the clip the person is, 0 to 1.
  double get progress {
    final total = _duration.inMilliseconds;
    if (total <= 0) return 0;
    return (_position.inMilliseconds / total).clamp(0.0, 1.0);
  }

  /// Opens the clip once and reads its length. Safe to call from every rebuild.
  Future<void> prepare() => _opening ??= _open();

  Future<void> _open() async {
    try {
      await _audio.open(url);
      if (_disposed) return;
      _ready = true;
      _failed = false;
      notifyListeners();
    } catch (_) {
      if (_disposed) return;
      _failed = true;
      notifyListeners();
    }
  }

  void _heardDuration(Duration d) {
    if (_disposed || d <= Duration.zero) return;
    _duration = d;
    notifyListeners();
  }

  void _heardPosition(Duration p) {
    if (_disposed) return;
    _position = p;
    notifyListeners();
  }

  void _heardPlaying(bool playing) {
    if (_disposed) return;
    _playing = playing;
    if (playing) _completed = false;
    notifyListeners();
  }

  void _finished() {
    if (_disposed) return;
    _playing = false;
    _completed = true;
    _position = _duration;
    notifyListeners();
  }

  /// The one control on the bubble: play, or pause.
  Future<void> toggle() async {
    if (_disposed) return;
    if (_playing) {
      await _audio.pause();
      return;
    }
    await VoiceClips.pauseOthers(this);
    if (!_ready) await prepare();
    if (_disposed || _failed) return;
    /* a finished note plays again from its start, the way a chat player does */
    if (_completed) {
      _completed = false;
      _position = Duration.zero;
      await _audio.seek(Duration.zero);
      notifyListeners();
    }
    await _audio.play();
  }

  /// Jump to a point in the clip, from a tap or a drag on the waveform.
  Future<void> seek(Duration at) async {
    if (_disposed) return;
    final total = _duration;
    final clamped = total > Duration.zero && at > total ? total : (at < Duration.zero ? Duration.zero : at);
    _position = clamped;
    _completed = false;
    notifyListeners();
    if (!_ready) await prepare();
    if (_disposed) return;
    await _audio.seek(clamped);
  }

  /// Seek by fraction of the whole clip, which is what the waveform's drag reports.
  Future<void> seekFraction(double fraction) {
    if (_duration <= Duration.zero) return Future.value();
    final at = Duration(milliseconds: (_duration.inMilliseconds * fraction.clamp(0.0, 1.0)).round());
    return seek(at);
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_audio.dispose());
    super.dispose();
  }
}

/// Every voice note the open conversation has drawn, by audio URL.
///
/// Two things depend on this being shared rather than per widget: the position survives the bubble
/// being rebuilt or scrolled out of view, and starting one voice note pauses the other, which is
/// what a chat player is expected to do.
class VoiceClips {
  VoiceClips._();

  static final Map<String, VoiceClip> _clips = <String, VoiceClip>{};

  /// How many clips may be opening at once. A long conversation draws many voice notes; opening
  /// every one of them at the same moment would put a burst of downloads on a phone connection.
  static int openAtOnce = 2;
  static int _opening = 0;
  static final List<VoiceClip> _waiting = <VoiceClip>[];

  static VoiceClip of(String url) => _clips.putIfAbsent(url, () => VoiceClip(url));

  /// Replaces the factory for a test, so a clip opens with the fake backend.
  static VoiceClip ofForTest(String url, VoiceAudio Function() audio) =>
      _clips.putIfAbsent(url, () => VoiceClip(url, audio: audio()));

  /// Opens a clip's audio, at most [openAtOnce] at a time.
  static Future<void> prepare(VoiceClip clip) async {
    if (clip.ready || clip.failed) return;
    if (_opening >= openAtOnce) {
      _waiting.add(clip);
      return;
    }
    _opening++;
    try {
      await clip.prepare();
    } finally {
      _opening--;
      if (_waiting.isNotEmpty) {
        final next = _waiting.removeAt(0);
        unawaited(prepare(next));
      }
    }
  }

  static Future<void> pauseOthers(VoiceClip keep) async {
    for (final clip in _clips.values) {
      if (identical(clip, keep) || !clip.playing) continue;
      await clip.toggle();
    }
  }

  static void disposeAll() {
    for (final clip in _clips.values) {
      clip.dispose();
    }
    _clips.clear();
    _waiting.clear();
    _opening = 0;
  }
}
