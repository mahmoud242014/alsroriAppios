import 'package:audioplayers/audioplayers.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../utilities/functions.dart';
import 'music_track.dart';

/// The site's structured music object, the same shape on stories and on reels:
///
///   "music": {"id": 12, "title": "Track", "artist": "Artist",
///             "audio_url": "https://...", "cover_url": "https://..." | null}
///
/// The key is present and null when the item has no track, so a missing key and
/// a null value both mean "no music" and the caller keeps its own fallback line.
Map? musicOf(dynamic item) {
  if (item is! Map) return null;
  String text(Object? v) => (v ?? '').toString().trim();
  String first(Object? a, Object? b) => text(a).isNotEmpty ? text(a) : text(b);

  /* The site sends a reel's track as a `music` object with audio_url and cover_url, and a
     story's as the four fields its own envelope carries: audio, audio_title, audio_artist
     and audio_cover, with audio a path relative to the site's uploads. Both shapes are read
     here and come out the same, so the card draws whichever one arrived. */
  final music = item['music'];
  final source = music is Map ? music : item;
  final id = text(source['id']);
  final title = first(source['title'], source['audio_title']);
  final artist = first(source['artist'], source['audio_artist']);
  final audio = absoluteUploadUrl(first(source['audio_url'], source['audio']));
  final cover = absoluteUploadUrl(first(source['cover_url'], source['audio_cover']));
  /* defensive: an empty object is not a track, so it must not blank the fallback */
  if (id.isEmpty && title.isEmpty && artist.isEmpty && audio.isEmpty && cover.isEmpty) {
    return null;
  }
  return <String, dynamic>{
    'id': id,
    'title': title,
    'artist': artist,
    'audio_url': audio,
    'cover_url': cover,
    /* The provider fields the site stores beside the track: the kind decides whether the card
       plays or points, links are the pills of a commercial track, and the licence and credit
       are the line under the title. Passed through untouched so nothing is invented here. */
    'kind': text(source['kind']).isNotEmpty ? text(source['kind']) : text(source['music_kind']),
    'provider': text(source['provider']),
    'ref': text(source['ref']),
    'duration': source['duration'],
    'license': first(source['license'], source['music_license']),
    'license_url': first(source['license_url'], source['music_license_url']),
    'credit_url': first(source['credit_url'], source['music_credit_url']),
    'links': source['links'] ?? source['music_pills'],
  };
}

String musicTitleOf(Map music) => (music['title'] ?? '').toString().trim();
String musicArtistOf(Map music) => (music['artist'] ?? '').toString().trim();
String musicAudioUrlOf(Map music) => (music['audio_url'] ?? '').toString().trim();
String musicCoverUrlOf(Map music) => (music['cover_url'] ?? '').toString().trim();

/// "Title • Artist", or whichever of the two the server actually sent.
String musicLabel(Map music) {
  final title = musicTitleOf(music);
  final artist = musicArtistOf(music);
  if (title.isNotEmpty && artist.isNotEmpty) return '$title • $artist';
  return title.isNotEmpty ? title : artist;
}

/// The music card on a reel or a story: the track's own cover when the server
/// sent one (the note icon when it did not), then "Title • Artist". Tapping
/// plays the track in place, and only when the server sent an audio URL.
///
/// Nothing here is invented: with no music the caller renders its own line.
class MusicCard extends StatefulWidget {
  final Map music;

  /// Key for the text, so a screen can keep its own stable key on the label.
  final Key? textKey;

  /// Test seams: audioplayers needs a platform plugin, so tests swap these in.
  static Future<void> Function(String url)? debugPlay;
  static Future<void> Function()? debugStop;

  const MusicCard({super.key, required this.music, this.textKey});

  @override
  State<MusicCard> createState() => _MusicCardState();
}

class _MusicCardState extends State<MusicCard> {
  AudioPlayer? _player;
  bool _playing = false;

  @override
  void dispose() {
    final p = _player;
    _player = null;
    if (p != null) p.dispose();
    super.dispose();
  }

  Future<void> _toggle() async {
    final url = musicAudioUrlOf(widget.music);
    if (url.isEmpty) return;
    if (_playing) {
      if (MusicCard.debugStop != null) {
        await MusicCard.debugStop!();
      } else {
        await _player?.stop();
      }
      if (mounted) setState(() => _playing = false);
      return;
    }
    if (MusicCard.debugPlay != null) {
      await MusicCard.debugPlay!(url);
    } else {
      final p = _player ??= AudioPlayer();
      p.onPlayerComplete.listen((_) {
        if (mounted) setState(() => _playing = false);
      });
      await p.play(UrlSource(url));
    }
    if (mounted) setState(() => _playing = true);
  }

  @override
  Widget build(BuildContext context) {
    final label = musicLabel(widget.music);
    final cover = musicCoverUrlOf(widget.music);
    final playable = musicAudioUrlOf(widget.music).isNotEmpty;
    /* A commercial track has nothing to play here: it is drawn as the card with its provider
       pills, while a licensed one keeps the compact line it has always had. */
    final track = MusicTrack.read(widget.music);
    if (track != null && track.isLink && track.pills.isNotEmpty) {
      return MusicTrackCard(track: track, onDark: true);
    }
    return InkWell(
      key: const ValueKey('music_card'),
      onTap: playable ? _toggle : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (cover.isEmpty)
            Icon(_playing ? Icons.pause : Icons.music_note,
                key: const ValueKey('music_card_note'),
                size: 14,
                color: Colors.white)
          else
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: CachedNetworkImage(
                key: const ValueKey('music_card_cover'),
                imageUrl: cover,
                width: 18,
                height: 18,
                fit: BoxFit.cover,
                errorWidget: (_, __, ___) => const Icon(Icons.music_note,
                    size: 14, color: Colors.white),
              ),
            ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(label,
                key: widget.textKey,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontSize: 12)),
          ),
          if (playable) ...[
            const SizedBox(width: 4),
            Icon(_playing ? Icons.pause_circle : Icons.play_circle_outline,
                size: 14, color: Colors.white70),
          ],
        ]),
      ),
    );
  }
}
