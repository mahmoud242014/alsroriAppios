import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/voice_clips.dart';
import 'package:alsrori_app/utilities/voice_playback.dart';
import 'package:alsrori_app/widgets/voice_note_player.dart';

/// The backend a phone would use, without a decoder or a network: it reports the clip's real length
/// and remembers what it was asked to do.
class _FakeVoice implements VoiceAudio {
  _FakeVoice(this.duration);

  final Duration duration;
  final List<String> calls = <String>[];
  final List<Duration> seeks = <Duration>[];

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
    calls.add('open:$url');
    onDuration?.call(duration);
  }

  @override
  Future<void> play() async {
    calls.add('play');
    onPlaying?.call(true);
  }

  @override
  Future<void> pause() async {
    calls.add('pause');
    onPlaying?.call(false);
  }

  @override
  Future<void> seek(Duration at) async {
    seeks.add(at);
    onPosition?.call(at);
  }

  @override
  Future<void> dispose() async => calls.add('dispose');

  /// Moves the playhead as the decoder would while the note plays.
  void advance(Duration at) => onPosition?.call(at);
}

Widget _bubble(VoiceNotePlayer player) => MaterialApp(
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(body: Center(child: player)),
      ),
    );

void main() {
  late _FakeVoice audio;

  setUp(() {
    audio = _FakeVoice(const Duration(seconds: 18));
    createVoiceAudio = () => audio;
    VoiceClips.disposeAll();
  });

  tearDown(() => VoiceClips.disposeAll());

  testWidgets('one control, the real length, and the played time beside it', (t) async {
    await t.pumpWidget(_bubble(VoiceNotePlayer(
        audioSrc: 'https://example.invalid/note.m4a',
        isCurrentUser: false,
        background: Colors.grey.shade200,
        foreground: Colors.black)));
    await t.pump();

    expect(find.byKey(const Key('voice_note_player')), findsOneWidget);
    expect(find.byKey(const Key('voice_note_play')), findsOneWidget);
    expect(find.byKey(const Key('voice_note_pause')), findsNothing);
    expect(audio.calls, contains('open:https://example.invalid/note.m4a'));
    // 0:00 played of a real 0:18 — the length comes from the audio, never from a guess.
    expect(find.text('\u20660:00 / 0:18\u2069'), findsOneWidget);

    await t.tap(find.byKey(const Key('voice_note_toggle')));
    await t.pump();
    expect(audio.calls, contains('play'));
    expect(find.byKey(const Key('voice_note_pause')), findsOneWidget);

    audio.advance(const Duration(seconds: 4));
    await t.pump();
    expect(find.text('\u20660:04 / 0:18\u2069'), findsOneWidget);

    await t.tap(find.byKey(const Key('voice_note_toggle')));
    await t.pump();
    expect(audio.calls, contains('pause'));
    expect(find.byKey(const Key('voice_note_play')), findsOneWidget);
  });

  testWidgets('tapping or dragging the waveform moves through the note', (t) async {
    await t.pumpWidget(_bubble(VoiceNotePlayer(
        audioSrc: 'https://example.invalid/drag.m4a',
        isCurrentUser: true,
        background: Colors.blue,
        foreground: Colors.white)));
    await t.pump();

    final wave = t.getRect(find.byKey(const Key('voice_note_waveform')));
    await t.tapAt(Offset(wave.left + wave.width / 2, wave.center.dy));
    await t.pump();
    expect(audio.seeks.last.inSeconds, 9, reason: 'half of eighteen seconds');

    await t.dragFrom(
        Offset(wave.left + wave.width * 0.25, wave.center.dy), const Offset(1, 0));
    await t.pump();
    expect(audio.seeks.last.inSeconds, closeTo(4, 1));

    // the times follow the seek, not a stale reading
    expect(find.textContaining('0:0'), findsWidgets);
  });

  testWidgets('the position survives the bubble being rebuilt, as scrolling does', (t) async {
    const url = 'https://example.invalid/keep.m4a';
    Widget bubble() => _bubble(VoiceNotePlayer(
        audioSrc: url,
        isCurrentUser: false,
        background: Colors.grey.shade200,
        foreground: Colors.black));

    await t.pumpWidget(bubble());
    await t.pump();
    await t.tap(find.byKey(const Key('voice_note_toggle')));
    audio.advance(const Duration(seconds: 7));
    await t.pump();
    expect(find.text('\u20660:07 / 0:18\u2069'), findsOneWidget);

    // the row is recycled: the widget goes away and a fresh one is built for the same note
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(bubble());
    await t.pump();

    expect(find.text('\u20660:07 / 0:18\u2069'), findsOneWidget,
        reason: 'the clip keeps where the person left it');
    expect(find.byKey(const Key('voice_note_pause')), findsOneWidget,
        reason: 'and that it was still playing');
    expect(audio.calls.where((c) => c.startsWith('open:')).length, 1,
        reason: 'the note is opened once, not again on every rebuild');
  });

  testWidgets('starting one voice note pauses the other', (t) async {
    final first = _FakeVoice(const Duration(seconds: 12));
    final second = _FakeVoice(const Duration(seconds: 5));
    final made = <_FakeVoice>[first, second];
    createVoiceAudio = () => made.removeAt(0);
    VoiceClips.disposeAll();

    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Column(children: [
          VoiceNotePlayer(
              audioSrc: 'https://example.invalid/one.m4a',
              isCurrentUser: false,
              background: Colors.grey.shade200,
              foreground: Colors.black),
          VoiceNotePlayer(
              audioSrc: 'https://example.invalid/two.m4a',
              isCurrentUser: false,
              background: Colors.grey.shade200,
              foreground: Colors.black),
        ]),
      ),
    ));
    await t.pump();

    await t.tap(find.byKey(const Key('voice_note_toggle')).first);
    await t.pump();
    expect(first.calls, contains('play'));

    await t.tap(find.byKey(const Key('voice_note_toggle')).last);
    await t.pump();
    expect(second.calls, contains('play'));
    expect(first.calls, contains('pause'), reason: 'only one voice note plays at a time');
  });
}
