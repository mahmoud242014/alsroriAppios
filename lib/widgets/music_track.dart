import 'dart:convert';

import 'package:audioplayers/audioplayers.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../utilities/functions.dart';
import 'in_app_link.dart';

/// A track the site attached to a post, a reel or a story, and the same type a search row
/// becomes before it is picked. Three payload shapes reach the app and they do not agree on
/// a single field name, so everything is read tolerantly here, once:
///
///   search row (GET feed/music/search), audio:
///     {kind:"audio", id, title, creator, duration, license, license_url, source,
///      audio_url, thumbnail, credit_url}
///   search row, link:
///     {kind:"link", id, title, artist, cover, links:[{name, url}]}
///   stored on a post/reel (the site's own music object):
///     {id, provider, kind, links:[{label, url}], ref, title, artist, duration, license,
///      license_url, credit_url, audio_url, cover_url}   <- artist holds the creator on audio
///   story feed item:
///     {music_kind, music_pills:"label|url;;label|url", music_license, music_license_url,
///      music_credit_url, audio, audio_title, audio_artist, audio_cover}
///
/// Two rules that matter: the pills come from music_pills on a story, because music_links
/// there arrives stringified as "[object Object]"; and stored names can still carry HTML
/// entities, sometimes escaped more than once, so they are decoded until they stop changing.
class MusicPill {
  final String label;
  final String url;
  const MusicPill({required this.label, required this.url});
}

class MusicTrack {
  /// 'audio' for a licensed track the site hosts, 'link' for a commercial one we may only
  /// point at. Never inferred from an empty field alone when the server said which it is.
  final String kind;
  final String id;
  final String ref;
  final String provider;
  final String title;
  final String artist;
  final int duration;
  final String license;
  final String licenseUrl;
  final String creditUrl;
  final String audioUrl;
  final String coverUrl;
  final List<MusicPill> pills;

  /// Where the site stored the sticker on the frame, as fractions of the frame's width and
  /// height. Null when the slide has no stored position, which is the older stories and every
  /// post: those keep the header chip.
  final double? posX;
  final double? posY;

  bool get hasPosition => posX != null && posY != null;

  const MusicTrack({
    required this.kind,
    this.id = '',
    this.ref = '',
    this.provider = '',
    this.title = '',
    this.artist = '',
    this.duration = 0,
    this.license = '',
    this.licenseUrl = '',
    this.creditUrl = '',
    this.audioUrl = '',
    this.coverUrl = '',
    this.pills = const [],
    this.posX,
    this.posY,
  });

  bool get isLink => kind == 'link';
  bool get playable => audioUrl.isNotEmpty;

  String get label {
    if (title.isNotEmpty && artist.isNotEmpty) return '$title • $artist';
    return title.isNotEmpty ? title : artist;
  }

  String get durationLabel {
    if (duration <= 0) return '';
    final m = duration ~/ 60, s = duration % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  /// What the attach call stores as the provider for this track.
  String get attachProvider {
    if (provider.isNotEmpty) return provider;
    return isLink ? 'musicbrainz' : 'openverse';
  }

  /// The provider's own id, which is what the attach call takes as `ref`.
  String get attachRef => ref.isNotEmpty ? ref : id;

  static String _s(Object? v) => v == null ? '' : v.toString().trim();

  /// Decodes entities until the text stops changing: the stored rows carry "&amp;amp;amp;"
  /// for a plain "&", and one pass would leave "&amp;" on the card.
  static String clean(Object? v) {
    var s = _s(v);
    for (var i = 0; i < 4; i++) {
      final next = decodeHtmlEntities(s);
      if (next == s) break;
      s = next;
    }
    return s;
  }

  /// "label|url;;label|url", the form a story item carries.
  static List<MusicPill> parsePills(Object? raw) {
    final s = _s(raw);
    if (s.isEmpty) return const [];
    final out = <MusicPill>[];
    for (final part in s.split(';;')) {
      final i = part.indexOf('|');
      if (i <= 0) continue;
      final label = part.substring(0, i).trim(), url = part.substring(i + 1).trim();
      if (url.isEmpty) continue;
      out.add(MusicPill(label: label.isEmpty ? url : label, url: url));
    }
    return out;
  }

  /// "music_pos" reaches the app as {x, y} in fractions of the frame. A stored row can also
  /// hand it back as JSON text or as a two-number list, so all three are read; anything that is
  /// not two numbers between 0 and 1 is no position at all, and the caller keeps its chip.
  static (double, double)? parsePos(Object? raw) {
    dynamic v = raw;
    if (v is String) {
      final text = v.trim();
      if (text.isEmpty) return null;
      try {
        v = jsonDecode(text);
      } catch (_) {
        return null;
      }
    }
    double? x, y;
    if (v is Map) {
      x = _num(v['x']);
      y = _num(v['y']);
    } else if (v is List && v.length >= 2) {
      x = _num(v[0]);
      y = _num(v[1]);
    }
    if (x == null || y == null) return null;
    if (x < 0 || x > 1 || y < 0 || y > 1) return null;
    return (x, y);
  }

  static double? _num(Object? v) {
    if (v is num) return v.toDouble();
    if (v is String) return double.tryParse(v.trim());
    return null;
  }

  static List<MusicPill> _pillList(Object? raw) {
    if (raw is List) {
      final out = <MusicPill>[];
      for (final l in raw) {
        if (l is! Map) continue;
        final url = _s(l['url']);
        if (url.isEmpty) continue;
        final name = _s(l['name']).isNotEmpty ? _s(l['name']) : _s(l['label']);
        out.add(MusicPill(label: name.isEmpty ? url : name, url: url));
      }
      return out;
    }
    if (raw is String) {
      final text = raw.trim();
      /* a stored row can come back as JSON text; decode it once and read the objects, and never
         run it through anything that would turn them into "[object Object]" */
      if (text.startsWith('[')) {
        try {
          final decoded = jsonDecode(text);
          if (decoded is List) return _pillList(decoded);
        } catch (_) {/* fall through to the plain form */}
      }
      return parsePills(text);
    }
    return const [];
  }

  /// Reads a search row or a stored music object. Null when there is nothing to draw, so a
  /// caller falls back to its own line instead of drawing an empty card.
  static MusicTrack? read(dynamic source) {
    if (source is! Map) return null;
    final audio = _s(source['audio_url']).isNotEmpty ? _s(source['audio_url']) : _s(source['audio']);
    final pills = _pillList(source['links']).isNotEmpty ? _pillList(source['links']) : parsePills(source['music_pills']);
    final pos = parsePos(source['music_pos']) ?? parsePos(source['music_position']);
    var kind = _s(source['kind']).toLowerCase();
    if (kind.isEmpty) kind = _s(source['music_kind']).toLowerCase();
    if (kind != 'audio' && kind != 'link') kind = audio.isNotEmpty ? 'audio' : 'link';

    final cover = [_s(source['cover_url']), _s(source['cover']), _s(source['thumbnail']), _s(source['audio_cover'])]
        .firstWhere((s) => s.isNotEmpty, orElse: () => '');
    final t = MusicTrack(
      kind: kind,
      id: _s(source['id']),
      ref: _s(source['ref']),
      provider: _s(source['provider']),
      title: clean(source['title']).isNotEmpty ? clean(source['title']) : clean(source['audio_title']),
      artist: clean(source['artist']).isNotEmpty
          ? clean(source['artist'])
          : (clean(source['creator']).isNotEmpty ? clean(source['creator']) : clean(source['audio_artist'])),
      duration: int.tryParse(_s(source['duration'])) ?? 0,
      license: _s(source['license']).isNotEmpty ? _s(source['license']) : _s(source['music_license']),
      licenseUrl: _s(source['license_url']).isNotEmpty ? _s(source['license_url']) : _s(source['music_license_url']),
      creditUrl: _s(source['credit_url']).isNotEmpty ? _s(source['credit_url']) : _s(source['music_credit_url']),
      audioUrl: audio.isEmpty ? '' : absoluteUploadUrl(audio),
      coverUrl: cover.isEmpty ? '' : absoluteUploadUrl(cover),
      pills: pills,
      posX: pos?.$1,
      posY: pos?.$2,
    );
    if (t.title.isEmpty && t.audioUrl.isEmpty && t.pills.isEmpty) return null;
    return t;
  }

  /// Reads the search answer: one list with both kinds in it, rows that carry nothing usable
  /// dropped rather than drawn.
  static List<MusicTrack> listFrom(Map<String, dynamic> body) {
    final data = body['data'];
    final rows = data is Map ? data['results'] : null;
    final out = <MusicTrack>[];
    for (final r in (rows is List ? rows : const [])) {
      final t = read(r);
      /* a result he cannot play and cannot follow is not a result */
      if (t != null && (t.playable || t.pills.isNotEmpty)) out.add(t);
    }
    return out;
  }

  /// The track on a feed item: a post's or reel's `music` object, or a story item's own
  /// audio_* / music_* fields. A reel keeps it under `music`; a story keeps it flat.
  static MusicTrack? ofItem(dynamic item) {
    if (item is! Map) return null;
    final nested = item['music'];
    if (nested is Map) return read(nested);
    return read(item);
  }
}

/// The card itself: cover, title and artist, then either a play control (licensed audio,
/// which only ever starts on a tap) or the provider pills (a commercial track, which opens
/// in the in-app viewer), with the credit and licence line under them.
class MusicTrackCard extends StatefulWidget {
  final MusicTrack track;

  /// Story and reel overlays sit on dark media, a post card on the light feed surface.
  final bool onDark;

  /// The story chrome draws a single compact line; a post card has room for the credit row.
  final bool compact;

  const MusicTrackCard({super.key, required this.track, this.onDark = false, this.compact = false});

  /// Test seams: audioplayers and the webview both need a platform.
  static Future<void> Function(String url)? debugPlay;
  static Future<void> Function()? debugStop;
  static Future<bool> Function(BuildContext?, String url)? debugOpen;

  @override
  State<MusicTrackCard> createState() => _MusicTrackCardState();
}

class _MusicTrackCardState extends State<MusicTrackCard> {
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
    if (!widget.track.playable) return;
    if (_playing) {
      if (MusicTrackCard.debugStop != null) {
        await MusicTrackCard.debugStop!();
      } else {
        await _player?.stop();
      }
      if (mounted) setState(() => _playing = false);
      return;
    }
    if (MusicTrackCard.debugPlay != null) {
      await MusicTrackCard.debugPlay!(widget.track.audioUrl);
    } else {
      final p = _player ??= AudioPlayer();
      p.onPlayerComplete.listen((_) {
        if (mounted) setState(() => _playing = false);
      });
      await p.play(UrlSource(widget.track.audioUrl));
    }
    if (mounted) setState(() => _playing = true);
  }

  Future<void> _open(String url) async {
    if (url.isEmpty) return;
    if (MusicTrackCard.debugOpen != null) {
      await MusicTrackCard.debugOpen!(context, url);
      return;
    }
    await openInApp(context, url);
  }

  Color get _fg => widget.onDark ? Colors.white : Colors.black87;
  Color get _dim => widget.onDark ? Colors.white70 : Colors.black54;

  @override
  Widget build(BuildContext context) {
    final t = widget.track;
    final credit = <String>[
      if (t.license.isNotEmpty) t.license.toUpperCase(),
      if (t.artist.isNotEmpty && t.title.isNotEmpty) t.artist,
    ].join(' · ');
    return Container(
      key: const ValueKey('music_track_card'),
      padding: EdgeInsets.symmetric(horizontal: widget.compact ? 0 : 10, vertical: widget.compact ? 3 : 8),
      decoration: widget.compact
          ? null
          : BoxDecoration(
              color: widget.onDark ? Colors.black.withValues(alpha: 0.35) : const Color(0xFFF2F3F5),
              borderRadius: BorderRadius.circular(10),
            ),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(mainAxisSize: MainAxisSize.min, children: [
          if (t.coverUrl.isEmpty)
            Icon(Icons.music_note, size: widget.compact ? 14 : 18, color: _fg)
          else
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: CachedNetworkImage(
                key: const ValueKey('music_track_cover'),
                imageUrl: t.coverUrl,
                width: widget.compact ? 18 : 40,
                height: widget.compact ? 18 : 40,
                fit: BoxFit.cover,
                errorWidget: (_, __, ___) => Icon(Icons.music_note, size: widget.compact ? 14 : 18, color: _fg),
              ),
            ),
          const SizedBox(width: 8),
          Flexible(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(t.title,
                  key: const ValueKey('music_track_title'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: _fg, fontSize: widget.compact ? 12 : 13, fontWeight: FontWeight.w600)),
              if (t.artist.isNotEmpty && !widget.compact)
                Text(t.artist,
                    key: const ValueKey('music_track_artist'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: _dim, fontSize: 11)),
            ]),
          ),
          if (t.playable) ...[
            const SizedBox(width: 6),
            IconButton(
              key: const ValueKey('music_track_play'),
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
              tooltip: _playing ? tr('Pause') : tr('Play'),
              icon: Icon(_playing ? Icons.pause_circle : Icons.play_circle_outline, color: _fg, size: widget.compact ? 18 : 26),
              onPressed: _toggle,
            ),
          ],
        ]),
        if (t.pills.isNotEmpty && !widget.compact)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Wrap(spacing: 6, runSpacing: 4, children: [
              for (final p in t.pills)
                ActionChip(
                  key: ValueKey('music_pill_${p.label}'),
                  visualDensity: VisualDensity.compact,
                  avatar: const Icon(Icons.play_arrow, size: 14),
                  label: Text(p.label, style: const TextStyle(fontSize: 11)),
                  onPressed: () => _open(p.url),
                ),
            ]),
          ),
        if (!widget.compact && (credit.isNotEmpty || t.creditUrl.isNotEmpty || t.licenseUrl.isNotEmpty))
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: InkWell(
              key: const ValueKey('music_track_credit'),
              onTap: (t.creditUrl.isNotEmpty || t.licenseUrl.isNotEmpty)
                  ? () => _open(t.creditUrl.isNotEmpty ? t.creditUrl : t.licenseUrl)
                  : null,
              child: Text(
                credit.isEmpty ? tr('Licence') : credit,
                key: const ValueKey('music_track_credit_text'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: _dim, fontSize: 10, decoration: TextDecoration.underline),
              ),
            ),
          ),
      ]),
    );
  }
}
