import 'package:easy_localization/easy_localization.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../utilities/functions.dart';
import 'music_card.dart';

/// An audio file the user picked and the app already uploaded to the site.
/// [source] is the site's own pending-upload handle, the value the music route
/// expects as "source".
class PickedMusicAudio {
  final String source;
  final String name;
  const PickedMusicAudio({required this.source, required this.name});
}

typedef MusicAudioPicker = Future<PickedMusicAudio?> Function();
typedef MusicCoverPicker = Future<String?> Function();

/// Test seams: file picking and the music route both need a platform.
Future<Map> Function(Map<String, dynamic> body)? debugReelMusicSend;
MusicAudioPicker? debugReelMusicPicker;
MusicCoverPicker? debugReelMusicCoverPicker;

Future<Map> _send(Map<String, dynamic> body) =>
    sendAPIRequest('feed/reel/music', method: 'POST', body: body);

/// Picks an audio file and uploads it through the site's own upload pipeline.
Future<PickedMusicAudio?> pickMusicAudio() async {
  final result = await FilePicker.platform.pickFiles(type: FileType.audio);
  final path = result?.files.single.path;
  if (path == null) return null;
  final file = result!.files.single;
  final response = await sendAPIRequest(
    'data/upload',
    method: 'UPLOAD',
    body: <String, String>{
      'type': 'audio',
      'handle': 'reel',
      'multiple': 'false',
      'name': file.name,
      'guid': getGUID(),
    },
    files: [path],
  );
  final data = response['body']?['data'];
  if (response['statusCode'] != 200 || data == null) return null;
  return PickedMusicAudio(
      source: data.toString(),
      name: file.name.replaceAll(RegExp(r'\.[A-Za-z0-9]+$'), ''));
}

/// Picks an image and uploads it as the track's cover.
Future<String?> pickMusicCover() async {
  final result = await FilePicker.platform.pickFiles(type: FileType.image);
  final path = result?.files.single.path;
  if (path == null) return null;
  final response = await sendAPIRequest(
    'data/upload',
    method: 'UPLOAD',
    body: <String, String>{
      'type': 'photos',
      'handle': 'x-image',
      'multiple': 'false',
      'name': result!.files.single.name,
      'guid': getGUID(),
    },
    files: [path],
  );
  final data = response['body']?['data'];
  if (response['statusCode'] != 200 || data == null) return null;
  return data.toString();
}

/// Add, change or remove the track on the user's own reel.
///
/// The sheet never invents anything: the title is required, the artist is
/// optional, and the card that appears afterwards is built from the server's
/// own answer. A refusal shows the site's message and leaves the reel as it
/// was; an answer the app cannot read keeps the choice and never resends.
class ReelMusicSheet extends StatefulWidget {
  final dynamic post;
  final Map? current;
  final void Function(Map? music) onSaved;
  final MusicAudioPicker? picker;
  final MusicCoverPicker? coverPicker;

  const ReelMusicSheet({
    super.key,
    required this.post,
    required this.current,
    required this.onSaved,
    this.picker,
    this.coverPicker,
  });

  @override
  State<ReelMusicSheet> createState() => _ReelMusicSheetState();
}

class _ReelMusicSheetState extends State<ReelMusicSheet> {
  late final TextEditingController _title =
      TextEditingController(text: musicTitleOf(widget.current ?? const {}));
  late final TextEditingController _artist =
      TextEditingController(text: musicArtistOf(widget.current ?? const {}));
  PickedMusicAudio? _audio;
  String? _cover;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _artist.dispose();
    super.dispose();
  }

  String get _postId => (widget.post['post_id'] ?? widget.post['id'] ?? '').toString();

  Future<void> _pick() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final picked = await (widget.picker ?? debugReelMusicPicker ?? pickMusicAudio)();
      if (!mounted) return;
      if (picked == null) {
        setState(() => _error = tr('Could not use that audio file'));
      } else {
        setState(() {
          _audio = picked;
          _error = null;
          if (_title.text.trim().isEmpty) _title.text = picked.name;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _error = tr('Could not use that audio file'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickCover() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final cover = await (widget.coverPicker ?? debugReelMusicCoverPicker ?? pickMusicCover)();
      if (!mounted) return;
      if (cover == null) {
        setState(() => _error = tr('Could not use that image'));
      } else {
        setState(() {
          _cover = cover;
          _error = null;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _error = tr('Could not use that image'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submit({bool remove = false}) async {
    if (_busy) return;
    final title = _title.text.trim();
    if (!remove && title.isEmpty) {
      setState(() => _error = tr('A title is required'));
      return;
    }
    if (!remove && _audio == null) {
      setState(() => _error = tr('Pick an audio file first'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final body = <String, dynamic>{
      'post_id': _postId,
      'source': remove ? '' : _audio!.source,
      'event_id': getGUID(),
      if (!remove) 'title': title,
      if (!remove && _artist.text.trim().isNotEmpty) 'artist': _artist.text.trim(),
      if (!remove && _cover != null) 'cover': _cover,
    };
    try {
      final response = await (debugReelMusicSend ?? _send)(body);
      final code = response['statusCode'];
      final data = response['body']?['data'];
      if (code == 200 && data is Map && data.containsKey('music')) {
        final music = data['music'];
        widget.onSaved(music is Map ? Map<String, dynamic>.from(music) : null);
        if (mounted) Navigator.of(context).maybePop();
        return;
      }
      final message = response['body']?['message']?.toString();
      setState(() {
        _busy = false;
        /* a refusal is the site's own words; anything else is left unconfirmed
           on purpose, and the same event id is never sent again */
        _error = (code == 400 || code == 403 || code == 404)
            ? (message ?? tr('Could not save the music'))
            : tr('Music not confirmed. Check the reel.');
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = tr('Music not confirmed. Check the reel.');
        });
      }
    }
  }

  Future<void> _confirmRemove() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr('Remove music?')),
        content: Text(tr('The track will be removed from this reel.')),
        actions: [
          TextButton(
              key: const ValueKey('reel-music-remove-cancel'),
              onPressed: () => Navigator.pop(c, false),
              child: Text(tr('Cancel'))),
          TextButton(
              key: const ValueKey('reel-music-remove-confirm'),
              onPressed: () => Navigator.pop(c, true),
              child: Text(tr('Remove'))),
        ],
      ),
    );
    if (ok == true) await _submit(remove: true);
  }

  @override
  Widget build(BuildContext context) {
    final hasTrack = widget.current != null;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(hasTrack ? tr('Change music') : tr('Add music'),
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
          const SizedBox(height: 12),
          Row(children: [
            OutlinedButton.icon(
              key: const ValueKey('reel-music-pick'),
              onPressed: _busy ? null : _pick,
              icon: const Icon(Icons.library_music_outlined, size: 18),
              label: Text(tr('Pick audio')),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                _audio?.name ?? tr('No audio picked yet'),
                key: const ValueKey('reel-music-audio-name'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ]),
          const SizedBox(height: 8),
          TextField(
            key: const ValueKey('reel-music-title'),
            controller: _title,
            decoration: InputDecoration(labelText: tr('Title')),
            textInputAction: TextInputAction.next,
          ),
          TextField(
            key: const ValueKey('reel-music-artist'),
            controller: _artist,
            decoration: InputDecoration(labelText: tr('Artist (optional)')),
          ),
          const SizedBox(height: 8),
          Row(children: [
            OutlinedButton.icon(
              key: const ValueKey('reel-music-cover-pick'),
              onPressed: _busy ? null : _pickCover,
              icon: const Icon(Icons.image_outlined, size: 18),
              label: Text(tr('Cover (optional)')),
            ),
            const SizedBox(width: 8),
            if (_cover != null)
              Text(tr('Cover chosen'), key: const ValueKey('reel-music-cover-chosen')),
          ]),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_error!,
                  key: const ValueKey('reel-music-error'),
                  style: const TextStyle(color: Colors.redAccent, fontSize: 12)),
            ),
          const SizedBox(height: 12),
          Row(children: [
            FilledButton(
              key: const ValueKey('reel-music-save'),
              onPressed: _busy ? null : () => _submit(),
              child: Text(tr('Save music')),
            ),
            const Spacer(),
            if (hasTrack)
              TextButton(
                key: const ValueKey('reel-music-remove'),
                onPressed: _busy ? null : _confirmRemove,
                child: Text(tr('Remove music')),
              ),
          ]),
        ]),
      ),
    );
  }
}
