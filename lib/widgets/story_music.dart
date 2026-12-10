import 'package:audioplayers/audioplayers.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'in_app_link.dart';
import 'music_track.dart';

/// A story's track, in the shape he asked for at 10:34: a small chip beside the author's
/// name in the header, a song view behind it, and the track playing under the story from
/// the moment the story opens.
///
/// Three pieces, one player:
///  * [StoryMusicChip] the header chip: cover and title, nothing else.
///  * [showStorySongSheet] the song view: cover, title, artist, then either the provider
///    pills (a commercial track we may only point at) or one play control. That control
///    drives the same player the story is already using, so the sheet and the story can
///    never play the same track twice.
///  * [StoryMusicAudio] the player: one track, looped, owned by the viewer. A new slide
///    replaces the track; the same slide leaves it alone, so a pause the viewer made holds.

/// The chip in the story header: the track's cover (a note when the site sent no cover) and
/// its title, small enough to sit under the author's name.
class StoryMusicChip extends StatelessWidget {
  final MusicTrack track;
  final bool playing;
  final VoidCallback? onTap;

  /// The sticker the site draws where the author dropped the track on the frame, rather than
  /// the small chip beside the name: same content, bigger, and it is the site's own object.
  final bool sticker;

  const StoryMusicChip({super.key, required this.track, this.playing = false, this.onTap, this.sticker = false});

  /// The site can store a story's audio with no title at all; the old line said "Original
  /// audio" for that, and the chip keeps saying it rather than showing a blank pill.
  String get label {
    if (track.title.isNotEmpty) return track.title;
    if (track.artist.isNotEmpty) return track.artist;
    return tr('Original audio');
  }

  /// A licensed track plays, so it shows the play mark. A commercial one has nothing to play
  /// here at all: it points at the provider, and its mark says so instead of pretending.
  IconData get mark {
    if (track.playable) return playing ? Icons.graphic_eq : Icons.play_arrow;
    return track.pills.isEmpty ? Icons.music_note : Icons.open_in_new;
  }

  @override
  Widget build(BuildContext context) {
    final cover = sticker ? 26.0 : 18.0;
    return GestureDetector(
      key: Key(sticker ? 'story_music_sticker' : 'story_music_chip'),
      onTap: onTap,
      child: Container(
        constraints: BoxConstraints(maxWidth: sticker ? 190 : 168),
        padding: EdgeInsetsDirectional.only(
            start: sticker ? 4 : 3, end: sticker ? 10 : 8, top: sticker ? 4 : 3, bottom: sticker ? 4 : 3),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: sticker ? 0.45 : 0.38),
          borderRadius: BorderRadius.circular(sticker ? 18 : 14),
          border: sticker ? Border.all(color: Colors.white24) : null,
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (track.coverUrl.isEmpty)
            Container(
              width: cover,
              height: cover,
              decoration: const BoxDecoration(color: Colors.white24, shape: BoxShape.circle),
              child: Icon(Icons.music_note, size: cover * 0.66, color: Colors.white),
            )
          else
            ClipRRect(
              borderRadius: BorderRadius.circular(cover / 2),
              child: CachedNetworkImage(
                key: const Key('story_music_cover'),
                imageUrl: track.coverUrl,
                width: cover,
                height: cover,
                fit: BoxFit.cover,
                errorWidget: (_, __, ___) => Icon(Icons.music_note, size: cover * 0.66, color: Colors.white),
              ),
            ),
          SizedBox(width: sticker ? 7 : 5),
          Flexible(
            child: Text(
              label,
              key: const Key('story_music_title'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  color: Colors.white, fontSize: sticker ? 13 : 11.5, fontWeight: FontWeight.w600),
            ),
          ),
          SizedBox(width: sticker ? 6 : 4),
          Icon(mark, key: const Key('story_music_mark'), size: sticker ? 15 : 13, color: Colors.white70),
        ]),
      ),
    );
  }
}

/// The song view behind the chip: what the track is, who made it, and the way to it. A
/// licensed track has nothing to open, so it gets the play control; a commercial one gets
/// its provider pills.
class StorySongSheet extends StatefulWidget {
  final MusicTrack track;

  /// The viewer's player state, so the control here and the sound under the story are the
  /// same thing rather than two players running at once.
  final ValueListenable<bool> playing;
  final VoidCallback onTogglePlay;

  /// Test seam: the in-app viewer needs a platform.
  static Future<bool> Function(BuildContext?, String url)? debugOpen;

  const StorySongSheet({super.key, required this.track, required this.playing, required this.onTogglePlay});

  @override
  State<StorySongSheet> createState() => _StorySongSheetState();
}

class _StorySongSheetState extends State<StorySongSheet> {
  Future<void> _open(String url) => openStoryProvider(context, url);

  @override
  Widget build(BuildContext context) {
    final t = widget.track;
    final credit = t.license.isNotEmpty ? t.license.toUpperCase() : tr('Licence');
    final creditTarget = t.creditUrl.isNotEmpty ? t.creditUrl : t.licenseUrl;
    return Container(
      key: const Key('story_song_sheet'),
      decoration: const BoxDecoration(
        color: Color(0xFF1B1B1D),
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      padding: EdgeInsets.fromLTRB(16, 10, 16, 16 + MediaQuery.paddingOf(context).bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Center(
          child: Container(
            width: 36,
            height: 4,
            margin: const EdgeInsets.only(bottom: 14),
            decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(2)),
          ),
        ),
        Row(children: [
          if (t.coverUrl.isEmpty)
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(color: Colors.white12, borderRadius: BorderRadius.circular(6)),
              child: const Icon(Icons.music_note, color: Colors.white70),
            )
          else
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: CachedNetworkImage(
                key: const Key('story_song_cover'),
                imageUrl: t.coverUrl,
                width: 56,
                height: 56,
                fit: BoxFit.cover,
                errorWidget: (_, __, ___) => Container(
                  width: 56,
                  height: 56,
                  color: Colors.white12,
                  child: const Icon(Icons.music_note, color: Colors.white70),
                ),
              ),
            ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                t.title.isNotEmpty ? t.title : tr('Original audio'),
                key: const Key('story_song_title'),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600),
              ),
              if (t.artist.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    t.artist,
                    key: const Key('story_song_artist'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white70, fontSize: 12),
                  ),
                ),
              if (t.durationLabel.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(t.durationLabel, style: const TextStyle(color: Colors.white38, fontSize: 11)),
                ),
            ]),
          ),
          if (t.playable)
            ValueListenableBuilder<bool>(
              valueListenable: widget.playing,
              builder: (_, on, __) => IconButton(
                key: const Key('story_song_play'),
                tooltip: on ? tr('Pause') : tr('Play'),
                iconSize: 38,
                color: Colors.white,
                icon: Icon(on ? Icons.pause_circle_filled : Icons.play_circle_fill),
                onPressed: widget.onTogglePlay,
              ),
            ),
        ]),
        if (t.pills.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Wrap(spacing: 8, runSpacing: 6, children: [
              for (final p in t.pills)
                ActionChip(
                  key: Key('story_song_pill_${p.label}'),
                  avatar: const Icon(Icons.open_in_new, size: 14),
                  label: Text(p.label, style: const TextStyle(fontSize: 12)),
                  onPressed: () => _open(p.url),
                ),
            ]),
          ),
        if (t.license.isNotEmpty || t.creditUrl.isNotEmpty || t.licenseUrl.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: InkWell(
              key: const Key('story_song_credit'),
              onTap: creditTarget.isEmpty ? null : () => _open(creditTarget),
              child: Text(
                credit,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white54, fontSize: 11, decoration: TextDecoration.underline),
              ),
            ),
          ),
        const SizedBox(height: 4),
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: TextButton(
            key: const Key('story_song_close'),
            onPressed: () => Navigator.of(context).maybePop(),
            child: Text(tr('Close')),
          ),
        ),
      ]),
    );
  }
}

Future<void> showStorySongSheet(
  BuildContext context, {
  required MusicTrack track,
  required ValueListenable<bool> playing,
  required VoidCallback onTogglePlay,
}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    elevation: 0,
    builder: (_) => StorySongSheet(track: track, playing: playing, onTogglePlay: onTogglePlay),
  );
}

/// What a tap on the chip or the sticker does. A track that carries audio opens the song view,
/// where the play control and the licence line live. A commercial track with no audio at all has
/// nothing to play, so it opens the provider, the way the site's own link does, instead of showing
/// a play control that could never play.
Future<void> openStoryMusic(BuildContext context, MusicTrack track, {required VoidCallback onSongView}) async {
  if (track.playable || track.pills.isEmpty) {
    onSongView();
    return;
  }
  await openStoryProvider(context, track.pills.first.url);
}

Future<void> openStoryProvider(BuildContext context, String url) async {
  if (url.isEmpty) return;
  if (StorySongSheet.debugOpen != null) {
    await StorySongSheet.debugOpen!(context, url);
    return;
  }
  await openInApp(context, url);
}

/// The story viewer's player. One track at a time, looped while its slide is the one
/// showing, and never started from a widget that draws it: the viewer decides.
class StoryMusicAudio {
  /// Test seams: audioplayers needs a platform plugin.
  static Future<void> Function(String url)? debugPlay;
  static Future<void> Function()? debugPause;
  static Future<void> Function()? debugResume;
  static Future<void> Function()? debugStop;

  AudioPlayer? _player;
  String _url = '';
  bool _paused = false;
  bool _muted = false;
  final ValueNotifier<bool> playing = ValueNotifier<bool>(false);

  /// The track the player is pointed at, empty when nothing should be playing.
  String get url => _url;

  /// Points the player at the track of the slide that is showing. A different track
  /// replaces the old one and starts from its beginning; the same track is left as it is,
  /// so a pause the viewer made in the song view is not undone by the next rebuild.
  Future<void> start(String url) async {
    if (url == _url) return;
    await _silence();
    if (url.isEmpty) return;
    _url = url;
    _paused = false;
    await _play(url);
  }

  Future<void> _play(String url) async {
    if (debugPlay != null) {
      await debugPlay!(url);
    } else {
      final p = _player ??= AudioPlayer();
      await p.setReleaseMode(ReleaseMode.loop);
      await p.setVolume(_muted ? 0 : 1);
      await p.play(UrlSource(url));
    }
    playing.value = true;
  }

  /// The viewer's mute control silences the track as well as a video's own sound.
  Future<void> setMuted(bool muted) async {
    _muted = muted;
    await _player?.setVolume(muted ? 0 : 1);
  }

  /// A hold, the reply sheet or the viewers sheet: keep the position, drop the sound.
  Future<void> pause() async {
    if (_url.isEmpty || _paused) return;
    _paused = true;
    playing.value = false;
    if (debugPause != null) {
      await debugPause!();
      return;
    }
    await _player?.pause();
  }

  Future<void> resume() async {
    if (_url.isEmpty || !_paused) return;
    _paused = false;
    playing.value = true;
    if (debugResume != null) {
      await debugResume!();
      return;
    }
    await _player?.resume();
  }

  /// The story closed, or the slide has nothing to play.
  Future<void> stop() => _silence();

  Future<void> _silence() async {
    if (_url.isEmpty) {
      playing.value = false;
      return;
    }
    _url = '';
    _paused = false;
    playing.value = false;
    if (debugStop != null) {
      await debugStop!();
      return;
    }
    await _player?.stop();
  }

  Future<void> dispose() async {
    final p = _player;
    _player = null;
    final had = _url.isNotEmpty;
    _url = '';
    _paused = false;
    if (had) {
      /* closing the viewer stops the sound, not just drops the reference */
      playing.value = false;
      if (debugStop != null) {
        await debugStop!();
      } else {
        await p?.stop();
      }
    }
    playing.dispose();
    await p?.dispose();
  }
}
