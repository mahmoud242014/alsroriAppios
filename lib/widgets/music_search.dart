import 'dart:async';
import 'dart:math';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../utilities/functions.dart';
import 'music_track.dart';

/// Test seam: the search call, replaceable so the sheet runs without a platform.
Future<Map<String, dynamic>> Function(String endpoint, {String method, Map<String, dynamic>? body, Map<String, dynamic>? query}) musicApi =
    (endpoint, {method = 'GET', body, query}) =>
        sendAPIRequest(endpoint, method: method, body: body, queryParameters: query);

/// One idempotency key for one attach. A retry sends the same key, so the site cannot attach
/// the same track twice; a different pick gets a different key.
String musicEventId() {
  final r = Random();
  return 'mu_${DateTime.now().millisecondsSinceEpoch}_${r.nextInt(1 << 32).toRadixString(36)}';
}

/// Sets the track on a post or a reel. An empty [ref] clears whatever is on it. The server
/// re-reads the track from the provider, so [ref] is the only thing the app chooses.
Future<Map<String, dynamic>> attachMusic({
  required String postId,
  required String provider,
  required String ref,
  required String eventId,
}) =>
    musicApi('feed/music/attach', method: 'POST', body: {
      'post_id': postId,
      'provider': provider,
      'ref': ref,
      'event_id': eventId,
    });

/// True when the site accepted the attach: 200 and its own success verdict.
bool musicAttachOk(Map<String, dynamic> r) {
  final b = r['body'];
  return r['statusCode'] == 200 && b is Map && b['status'] == 'success';
}

/// The picker the composer opens: one field, the two kinds of result in one list, tap to
/// pick. Returns the chosen [MusicTrack], or null when the sheet is dismissed.
class MusicSearchSheet extends StatefulWidget {
  /// How long the field waits after the last keystroke before it asks the site.
  final Duration debounce;
  const MusicSearchSheet({super.key, this.debounce = const Duration(milliseconds: 420)});

  @override
  State<MusicSearchSheet> createState() => _MusicSearchSheetState();
}

class _MusicSearchSheetState extends State<MusicSearchSheet> {
  final _q = TextEditingController();
  Timer? _timer;
  int _seq = 0;
  bool _loading = false;
  String? _error;
  List<MusicTrack> _rows = const [];
  bool _searched = false;

  @override
  void dispose() {
    _timer?.cancel();
    _q.dispose();
    super.dispose();
  }

  void _changed(String v) {
    _timer?.cancel();
    final q = v.trim();
    if (q.isEmpty) {
      setState(() {
        _rows = const [];
        _searched = false;
        _loading = false;
        _error = null;
      });
      return;
    }
    _timer = Timer(widget.debounce, () => _search(q));
  }

  Future<void> _search(String q) async {
    final seq = ++_seq;
    setState(() {
      _loading = true;
      _error = null;
    });
    String? err;
    var rows = const <MusicTrack>[];
    try {
      final r = await musicApi('feed/music/search', query: {'q': q});
      final b = r['body'];
      if (r['statusCode'] == 200 && b is Map && b['status'] == 'success') {
        rows = MusicTrack.listFrom(Map<String, dynamic>.from(b));
      } else if (r['statusCode'] == 200 && b is Map) {
        rows = MusicTrack.listFrom(Map<String, dynamic>.from(b));
      } else {
        err = tr('Could not search music right now.');
      }
    } catch (_) {
      err = tr('Could not search music right now.');
    }
    /* a slower earlier answer must never replace a newer one */
    if (!mounted || seq != _seq) return;
    setState(() {
      _loading = false;
      _searched = true;
      _rows = rows;
      _error = err;
    });
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr('Music'), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            const SizedBox(height: 8),
            TextField(
              key: const Key('music_search_field'),
              controller: _q,
              autofocus: true,
              textInputAction: TextInputAction.search,
              onChanged: _changed,
              onSubmitted: (v) {
                _timer?.cancel();
                if (v.trim().isNotEmpty) _search(v.trim());
              },
              decoration: InputDecoration(
                hintText: tr('Search for a song'),
                prefixIcon: const Icon(Icons.search),
                isDense: true,
                border: const OutlineInputBorder(),
              ),
            ),
            if (_loading)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Row(children: [
                  const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                  const SizedBox(width: 10),
                  Text(tr('Searching...'), key: const Key('music_loading')),
                ]),
              ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(_error!, key: const Key('music_error'), style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
            if (!_loading && _error == null && _searched && _rows.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(tr('No results, try another word'), key: const Key('music_empty')),
              ),
            if (_rows.isNotEmpty)
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: const EdgeInsets.only(top: 8),
                  itemCount: _rows.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (_, i) => _row(_rows[i]),
                ),
              ),
          ]),
        ),
      ),
    );
  }

  Widget _row(MusicTrack p) {
    final sub = <String>[
      if (p.artist.isNotEmpty) p.artist,
      if (p.durationLabel.isNotEmpty) p.durationLabel,
      if (p.isLink) p.pills.map((l) => l.label).join(' · '),
      if (!p.isLink && p.license.isNotEmpty) p.license,
    ].where((s) => s.isNotEmpty).join(' · ');
    return ListTile(
      key: Key('music_row_${p.id.isEmpty ? p.title : p.id}'),
      contentPadding: EdgeInsets.zero,
      leading: p.coverUrl.isEmpty
          ? Icon(p.isLink ? Icons.album_outlined : Icons.music_note)
          : ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: CachedNetworkImage(
                imageUrl: p.coverUrl,
                width: 40,
                height: 40,
                fit: BoxFit.cover,
                errorWidget: (_, __, ___) => Icon(p.isLink ? Icons.album_outlined : Icons.music_note),
              ),
            ),
      title: Text(p.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: sub.isEmpty ? null : Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: Icon(p.playable ? Icons.play_circle_outline : Icons.open_in_new, size: 20),
      onTap: () => Navigator.of(context).pop(p),
    );
  }
}
