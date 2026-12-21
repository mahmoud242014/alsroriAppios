import 'package:flutter/material.dart';

import '../utilities/voice_clips.dart';

/// The waveform of one voice note: bars whose heights come from the clip's own URL, so a note looks
/// the same every time it is drawn and two notes never share a shape.
///
/// The site stores no waveform data, so this is a drawing of the note's identity, not a measurement
/// of its sound. Nothing here claims to be the audio's loudness.
List<double> voiceWaveform(String seed, {int bars = 32}) {
  var h = 0x811c9dc5;
  for (final unit in seed.codeUnits) {
    h = ((h ^ unit) * 0x01000193) & 0x7fffffff;
  }
  final out = <double>[];
  for (var i = 0; i < bars; i++) {
    h = (h * 1103515245 + 12345) & 0x7fffffff;
    out.add(0.22 + (h % 1000) / 1000 * 0.78);
  }
  return out;
}

/// A voice note in a chat bubble, drawn the way Instagram draws one: the waveform inside the bubble,
/// one play/pause control, the time already played and the whole length, and a waveform you can tap
/// or drag to move through the note.
///
/// The clip itself lives in [VoiceClips], so scrolling away and back keeps the position.
class VoiceNotePlayer extends StatefulWidget {
  final String audioSrc;
  final bool isCurrentUser;

  /// The bubble's own colour, so the player sits inside the message rather than beside it.
  final Color background;

  /// The colour of the played part of the waveform, the time line and the control.
  final Color foreground;

  const VoiceNotePlayer({
    super.key,
    required this.audioSrc,
    required this.isCurrentUser,
    required this.background,
    required this.foreground,
  });

  @override
  State<VoiceNotePlayer> createState() => _VoiceNotePlayerState();
}

class _VoiceNotePlayerState extends State<VoiceNotePlayer> {
  late VoiceClip _clip = VoiceClips.of(widget.audioSrc);

  /// While a finger is down on the waveform the times follow the finger, not the audio.
  double? _dragging;

  @override
  void initState() {
    super.initState();
    VoiceClips.prepare(_clip);
  }

  @override
  void didUpdateWidget(covariant VoiceNotePlayer old) {
    super.didUpdateWidget(old);
    if (old.audioSrc != widget.audioSrc) {
      _clip = VoiceClips.of(widget.audioSrc);
      _dragging = null;
      VoiceClips.prepare(_clip);
    }
  }

  static String _clock(Duration d) {
    final m = d.inMinutes;
    final s = d.inSeconds % 60;
    return '$m:${s < 10 ? '0' : ''}$s';
  }

  /// The times are a number pair, so they keep their own direction inside an Arabic bubble.
  String get _times {
    final shown = _dragging == null
        ? _clip.position
        : Duration(
            milliseconds:
                (_clip.duration.inMilliseconds * _dragging!).round());
    return '\u2066${_clock(shown)} / ${_clock(_clip.duration)}\u2069';
  }

  void _scrub(double dx, double width, {bool commit = false}) {
    if (width <= 0) return;
    final f = (dx / width).clamp(0.0, 1.0);
    setState(() => _dragging = f);
    if (commit) {
      _clip.seekFraction(f);
      setState(() => _dragging = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _clip,
      builder: (context, _) {
        final bars = voiceWaveform(widget.audioSrc);
        final progress = _dragging ?? _clip.progress;
        return Container(
          key: const Key('voice_note_player'),
          width: 224,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: widget.background,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Row(children: [
            Semantics(
              button: true,
              label: _clip.playing ? 'إيقاف' : 'تشغيل',
              child: InkWell(
                key: const Key('voice_note_toggle'),
                onTap: _clip.failed ? null : _clip.toggle,
                customBorder: const CircleBorder(),
                child: SizedBox(
                  width: 34,
                  height: 34,
                  child: Icon(
                    _clip.playing ? Icons.pause : Icons.play_arrow,
                    key: ValueKey(_clip.playing ? 'voice_note_pause' : 'voice_note_play'),
                    color: widget.foreground,
                    size: 26,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: LayoutBuilder(builder: (context, box) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    GestureDetector(
                      key: const Key('voice_note_waveform'),
                      behavior: HitTestBehavior.opaque,
                      onTapDown: (d) => _scrub(d.localPosition.dx, box.maxWidth),
                      onTapUp: (d) => _scrub(d.localPosition.dx, box.maxWidth, commit: true),
                      onHorizontalDragStart: (d) => _scrub(d.localPosition.dx, box.maxWidth),
                      onHorizontalDragUpdate: (d) => _scrub(d.localPosition.dx, box.maxWidth),
                      onHorizontalDragEnd: (_) => _scrub(
                          box.maxWidth * (_dragging ?? progress), box.maxWidth,
                          commit: true),
                      child: SizedBox(
                        height: 26,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            for (var i = 0; i < bars.length; i++)
                              Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 0.6),
                                  child: FractionallySizedBox(
                                    alignment: Alignment.center,
                                    heightFactor: bars[i],
                                    child: DecoratedBox(
                                      decoration: BoxDecoration(
                                        color: widget.foreground.withValues(
                                            alpha: (i + 1) / bars.length <= progress
                                                ? 1
                                                : 0.38),
                                        borderRadius: BorderRadius.circular(2),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      _times,
                      key: const Key('voice_note_times'),
                      style: TextStyle(
                        color: widget.foreground.withValues(alpha: 0.85),
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                );
              }),
            ),
          ]),
        );
      },
    );
  }
}
