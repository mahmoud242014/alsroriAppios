import 'dart:async';
import '../../utilities/video_prepare.dart';
import '../../utilities/speaking_identity.dart';
import '../../widgets/mention_suggestions.dart';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';

import 'ai_compose_sheet.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart' show DateFormat;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:image_picker/image_picker.dart';
import 'package:video_player/video_player.dart';
import 'package:video_thumbnail/video_thumbnail.dart';

import '../../providers/feed_provider.dart';
import '../../providers/user_provider.dart';
import '../../widgets/family_badge.dart';
import '../../utilities/chunk_upload.dart';
import '../../utilities/converting_posts.dart';
import '../../utilities/direct_upload.dart';
import '../../providers/identity_provider.dart';
import '../../utilities/functions.dart';
import '../../utilities/upload_dedupe.dart';
import '../../utilities/background_upload_service.dart';
import '../../utilities/ios_background_upload.dart';
import '../../utilities/family_state.dart' show appLanguageCode;
import '../../utilities/upload_job.dart';
import '../../utilities/upload_activity.dart';
import '../../utilities/upload_queue.dart';
import '../../widgets/snackbar.dart';
import '../../widgets/upload_queue_view.dart';
import '../../utilities/pending_posts.dart';

/// Reads and the publish write of the composer. Replaceable in tests.
Future<Map<String, dynamic>> Function(String endpoint, {String? method, Map<String, dynamic>? body}) composerApi =
    (endpoint, {method, body}) => sendAPIRequest(endpoint, method: method ?? 'GET', body: body);
/// Test seam: people search for the composer's mention picker (GET feed/mentions?term=).
/// The response is {status, data: [{user_id, user_name, user_fullname, user_picture, mention: "[user_name]"}], has_more}.
Future<Map<String, dynamic>> Function(String endpoint, Map<String, dynamic> query) composerMentions =
    (endpoint, query) async => sendAPIRequest(endpoint, queryParameters: query);


/// New post: text and up to 10 photos, published on the viewer's own timeline.
/// Audience: public / friends / only me, offered only when the site lets users
/// choose (feed/modules audience_choice); otherwise the site forces public.
/// Test seam: returns the picked video instead of opening the gallery. Null in the app.
Future<XFile?> Function(String kind)? composerVideoPicker;

/// Test seam: performs the direct-to-storage upload. Null in the app, where the real mint/PUT/confirm
/// runs; a test replaces it to keep the network out of the widget tree.
Future<String?> Function(File file, String kind, void Function(int sent, int total) onProgress)?
    composerDirectUploader;

/// Test seam: performs the chunked video upload. Null in the app (the site's data/upload handler).
Future<String> Function(File file, String kind)? composerVideoUploader;

/// Test seam: extracts and uploads the poster frame. Null in the app.
Future<String?> Function(File video)? composerVideoPoster;

/// How long the picked video is, in seconds. The real one asks the file itself; null when it
/// cannot be read, and then the post simply carries no length.
Future<int?> Function(File video) composerVideoSeconds = (video) async {
  final c = VideoPlayerController.file(video);
  try {
    await c.initialize();
    final d = c.value.duration;
    return d > Duration.zero ? d.inSeconds : null;
  } catch (_) {
    return null;
  } finally {
    try {
      await c.dispose();
    } catch (_) {}
  }
};

class PostComposerScreen extends ConsumerStatefulWidget {
  /// Optional quick action chosen on the feed: 'photo', 'video' or 'poll'.
  final String? initialAction;

  /// Optional space target (Batch 4): post inside a page the viewer admins or a group/event
  /// the viewer belongs to. The server forces public privacy and re-checks membership/admin.
  final String? spaceType; /* page | group | event */
  final String? spaceId;
  final String? spaceTitle;

  const PostComposerScreen({super.key, this.initialAction, this.spaceType, this.spaceId, this.spaceTitle});

  @override
  ConsumerState<PostComposerScreen> createState() => _PostComposerScreenState();
}

class _PostComposerScreenState extends ConsumerState<PostComposerScreen>
    with WidgetsBindingObserver {
  final ScrollController _toolCtl = ScrollController();
  bool _cue = true;
  void _onTool() {
    if (!_toolCtl.hasClients) return;
    final more = _toolCtl.position.pixels < _toolCtl.position.maxScrollExtent - 1;
    if (more != _cue) setState(() => _cue = more);
  }

  static const _maxPhotos = 10;
  final _controller = TextEditingController();
  final _picker = ImagePicker();
  final List<File> _photos = [];
  bool _busy = false;
  String? _error;
  String _privacy = 'public';
  File? _video;
  int? _videoSeconds; /* the picked video's own length, null when it could not be read */
  String _videoKind = 'video'; /* video | reel */
  bool _canPoll = false;
  bool _pollMode = false;
  final List<TextEditingController> _pollCtl = [TextEditingController(), TextEditingController()];
  bool _canReel = false;
  bool _canVideo = false;
  List<Map<String, dynamic>> _cats = [];
  int? _catId;
  String? _uploadNote;
  /* One queue for the composer's life: a file that fails keeps its own row, its own error and its
     own retry, and a file that finished is never sent a second time. */
  /* three photos side by side; a video always goes alone */
  late final UploadQueue _uploads = UploadQueue(run: _runUpload, concurrency: 3);
  /* true once the remaining files belong to the background service, not to this screen */
  bool _handedOff = false;
  bool? _audienceChoice; /* null = not known yet (loading or the read failed) */
  bool _modulesFailed = false;
  /* feelings and location come from GET feed/composer/options; if that read fails the rows stay hidden */
  List<Map<String, dynamic>> _feelActions = [];
  List<Map<String, dynamic>> _feelValues = [];
  bool _canLocation = false;
  /* colored and scheduled posts: shown only when GET feed/composer/options says so */
  List<Map<String, dynamic>> _patterns = [];
  int _patternId = 0;
  bool _schedOn = false;
  DateTime? _schedAt;
  bool _locMode = false;
  String? _feelAction;
  String? _feelValue;
  String _feelLabel = '';
  final _locCtl = TextEditingController();
  final _albumCtl = TextEditingController();

  Future<void> _loadOptions() async {
    try {
      final r = await composerApi('feed/composer/options');
      final d = r['statusCode'] == 200 ? r['body']['data'] : null;
      if (d is Map && mounted) {
        setState(() {
          _feelActions = [for (final x in (d['feelings'] as List? ?? [])) if (x is Map) Map<String, dynamic>.from(x)];
          _feelValues = [for (final x in (d['feeling_values'] as List? ?? [])) if (x is Map) Map<String, dynamic>.from(x)];
          _canLocation = d['can_add_location'] == true;
          final ext = d['ext_enabled'] == true || d['ext_enabled'] == 1;
          _patterns = ext && (d['colored_posts_enabled'] == true || d['colored_posts_enabled'] == 1)
              ? [for (final x in (d['colored_patterns'] as List? ?? [])) if (x is Map && x['pattern_id'] != null) Map<String, dynamic>.from(x)]
              : [];
          _schedOn = ext && (d['schedule_enabled'] == true || d['schedule_enabled'] == 1);
        });
      }
    } catch (_) {}
  }

  Future<void> _pickFeeling() async {
    final action = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          for (final a in _feelActions)
            ListTile(key: ValueKey('feel-action-${a['action']}'), title: Text(a['text'].toString()), onTap: () => Navigator.pop(ctx, a)),
        ]),
      ),
    );
    if (action == null || !mounted) return;
    final act = action['action'].toString();
    String? value;
    String valueLabel = '';
    if (act == 'Feeling') {
      value = await showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        builder: (ctx) => SafeArea(
          child: ListView(shrinkWrap: true, children: [
            for (final v in _feelValues)
              ListTile(key: ValueKey('feel-value-${v['action']}'), title: Text(v['text'].toString()), onTap: () => Navigator.pop(ctx, v['action'].toString())),
          ]),
        ),
      );
      valueLabel = _feelValues.firstWhere((v) => v['action'] == value, orElse: () => {'text': value})['text'].toString();
    } else {
      final c = TextEditingController();
      value = await showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        builder: (ctx) => Padding(
          padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.of(ctx).viewInsets.bottom),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              key: const ValueKey('feel-text'),
              controller: c,
              autofocus: true,
              maxLength: 100,
              decoration: InputDecoration(hintText: (action['placeholder'] ?? '').toString().isEmpty ? action['text'].toString() : action['placeholder'].toString()),
              onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
            ),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: FilledButton(key: const ValueKey('feel-done'), onPressed: () => Navigator.pop(ctx, c.text.trim()), child: Text(tr('Done'))),
            ),
          ]),
        ),
      );
    }
    if (value == null || value.isEmpty || !mounted) return;
    setState(() {
      _feelAction = act;
      _feelValue = value;
      _feelLabel = '${action['text']}: ${valueLabel.isEmpty ? value : valueLabel}';
    });
  }

  @override
  void initState() {
    super.initState();
    _toolCtl.addListener(_onTool);
    WidgetsBinding.instance.addPostFrameCallback((_) => _onTool());
    _loadModules();
    _loadOptions();
    _uploads.addListener(_onUploads);
    WidgetsBinding.instance.addObserver(this);
  }

  Future<void> _loadModules() async {
    if (mounted) setState(() => _modulesFailed = false);
    try {
      final r = await composerApi('feed/modules');
      final data = r['statusCode'] == 200 ? r['body']['data'] : null;
      final c = data == null ? null : data['audience_choice'];
      if (!mounted) return;
      if (data != null) {
        _canPoll = data['can_add_polls_posts'] == 1;
        _canReel = data['can_add_reels'] == 1;
        _canVideo = data['can_upload_videos'] == 1;
        _cats = [for (final x in (data['video_categories'] as List? ?? [])) Map<String, dynamic>.from(x as Map)];
      }
      _runInitialAction();
      if (c == 1 || c == 0) {
        setState(() {
          _audienceChoice = c == 1;
          if (c == 0) _privacy = 'public'; /* the site confirmed it publishes everything as public */
        });
      } else {
        setState(() => _modulesFailed = true); /* unknown: keep any selection, block posting */
      }
    } catch (_) {
      if (mounted) setState(() => _modulesFailed = true);
    }
  }

  bool _initialDone = false;

  /* quick action from the feed bar: each one does its own thing, or says it is not available */
  void _runInitialAction() {
    if (_initialDone || widget.initialAction == null) return;
    _initialDone = true;
    switch (widget.initialAction) {
      case 'photo':
        WidgetsBinding.instance.addPostFrameCallback((_) => _pick());
        break;
      case 'video':
        if (_canVideo) {
          WidgetsBinding.instance.addPostFrameCallback((_) => _pickVideo('video'));
        } else {
          _notAvailable('Video');
        }
        break;
      case 'poll':
        if (_canPoll) {
          setState(() => _pollMode = true);
        } else {
          _notAvailable('Poll');
        }
        break;
    }
  }

  void _notAvailable(String what) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('${tr(what)}: ${tr('not available for your account')}')));
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _uploads.removeListener(_onUploads);
    _uploads.dispose();
    _toolCtl.dispose();
    _locCtl.dispose();
    _albumCtl.dispose();
    for (final c in _pollCtl) {
      c.dispose();
    }
    _controller.dispose();
    super.dispose();
  }

  /* a colored post is text only: photos, video, poll and album title switch it off */
  bool get _plainText => _photos.isEmpty && _video == null && !_pollMode;
  int get _colorId => _plainText && !_inSpaceNoColor ? _patternId : 0;
  bool get _inSpaceNoColor => false;
  Map<String, dynamic>? get _pattern {
    final id = _colorId;
    if (id == 0) return null;
    for (final x in _patterns) {
      if ('${x['pattern_id']}' == '$id') return x;
    }
    return null;
  }

  Color _hex(dynamic v, Color fallback) {
    final t = '${v ?? ''}'.replaceAll('#', '');
    final n = int.tryParse(t.length == 6 ? 'FF$t' : t, radix: 16);
    return n == null ? fallback : Color(n);
  }

  String _utc(DateTime d) {
    final u = d.toUtc();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${u.year}-${two(u.month)}-${two(u.day)} ${two(u.hour)}:${two(u.minute)}:${two(u.second)}';
  }

  Future<void> _pickSchedule() async {
    final now = DateTime.now();
    final d = await showDatePicker(context: context, initialDate: _schedAt ?? now.add(const Duration(hours: 1)), firstDate: now, lastDate: now.add(const Duration(days: 365)));
    if (d == null || !mounted) return;
    final tm = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(_schedAt ?? now.add(const Duration(hours: 1))));
    if (tm == null || !mounted) return;
    setState(() => _schedAt = DateTime(d.year, d.month, d.day, tm.hour, tm.minute));
  }

  bool get _inSpace => widget.spaceType != null && widget.spaceId != null;
  bool get _canPost => !_busy && _audienceChoice != null && ((_pollMode ? (_controller.text.trim().isNotEmpty && _pollOptions.length >= 2) : (_controller.text.trim().isNotEmpty || _photos.isNotEmpty || _video != null)) && (_video == null || _videoKind == 'reel' || _catId != null));

  Future<void> _pick() async {
    final files = await _picker.pickMultiImage();
    if (files.isEmpty || !mounted) return;
    setState(() {
      for (final f in files) {
        if (_photos.length < _maxPhotos) _photos.add(File(f.path));
      }
    });
  }

  List<String> get _pollOptions => [for (final c in _pollCtl) if (c.text.trim().isNotEmpty) c.text.trim()];

  Future<void> _pickVideo(String kind) async {
    final seam = composerVideoPicker;
    final f = seam != null ? await seam(kind) : await _picker.pickVideo(source: ImageSource.gallery);
    if (f == null || !mounted) return;
    setState(() {
      _video = File(f.path);
      _videoKind = kind;
      _videoSeconds = null;
      _photos.clear();
      _albumCtl.clear();
      if (kind == 'video' && _cats.length == 1) _catId = _cats.first['id'] as int?;
    });
    final seconds = await composerVideoSeconds(File(f.path));
    if (seconds != null && mounted) setState(() => _videoSeconds = seconds);
  }

  /// Poster frame for the video, uploaded as a photo the publish call can reference.
  /// A failure here never blocks posting: the host's ffmpeg (when on) makes one instead.
  Future<String?> _uploadPoster(File video) async {
    final seam = composerVideoPoster;
    if (seam != null) return seam(video);
    if (kIsWeb) return null;
    try {
      final path = await VideoThumbnail.thumbnailFile(
        video: video.path,
        thumbnailPath: (await Directory.systemTemp.createTemp('poster')).path,
        imageFormat: ImageFormat.JPEG,
        maxWidth: 720,
        quality: 80,
      );
      if (path == null) return null;
      final up = await sendAPIRequest(
        'data/upload',
        method: 'UPLOAD',
        body: <String, String>{'type': 'photos', 'handle': 'x-image', 'multiple': 'false', 'name': 'poster_${DateTime.now().millisecondsSinceEpoch}.jpg', 'guid': getGUID()},
        files: [path],
      );
      if (up['statusCode'] != 200 || up['body']?['data'] == null) return null;
      return up['body']['data'].toString();
    } catch (_) {
      return null;
    }
  }

  /// The site converts a video before it shows it anywhere, so a processing publish is followed by
  /// two refreshes: soon enough to catch a fast conversion, and once more before the placeholder
  /// expires. The container outlives this screen, so the timers are not tied to the composer.
  void _refreshSoon(ProviderContainer container) {
    for (final after in const [Duration(seconds: 10), Duration(seconds: 25)]) {
      Future<void>.delayed(after, () {
        try {
          container.invalidate(feedProvider);
        } catch (_) {/* nothing to refresh */}
      });
    }
  }

  void _onUploads() {
    if (mounted) setState(() {});
  }

  /// One file through the site's own upload route, with byte progress and an abort the queue pulls
  /// when the person cancels. A file the site already holds by sha256 is not sent again.
  Future<UploadResult> _runUpload(
    UploadItem item, {
    required void Function(int sent, int total) onProgress,
    required bool Function() isCancelled,
  }) async {
    var file = File(item.path);
    if (item.isPhoto) {
      final hit = await checkUploaded(file, 'photos');
      if (hit != null && hit.found) {
        if (mounted) setState(() => _uploadNote = tr('Already uploaded, publishing instantly'));
        return UploadResult.done(hit.src);
      }
      final abort = Completer<void>();
      /* a photo is one request, so cancellation is watched and the request is aborted in place */
      final watch = Timer.periodic(const Duration(milliseconds: 300), (_) {
        if (isCancelled() && !abort.isCompleted) abort.complete();
      });
      try {
        final up = await sendAPIRequest(
          'data/upload',
          method: 'UPLOAD',
          body: <String, String>{
            'type': 'photos',
            'handle': 'x-image',
            'multiple': 'false',
            'name': 'post_${DateTime.now().millisecondsSinceEpoch}.jpg',
            'guid': getGUID(),
          },
          files: [file.path],
          onSendProgress: onProgress,
          abortTrigger: abort.future,
        );
        final data = up['body']?['data'];
        if (up['statusCode'] != 200 || data == null) {
          final said = (up['body']?['message'] ?? '').toString().trim();
          return UploadResult.failed(said.isEmpty ? tr('Photo upload failed') : said);
        }
        return UploadResult.done(data.toString());
      } on http.ClientException {
        /* the only thing that aborts this request is the person cancelling that file */
        return const UploadResult.cancelled();
      } catch (e) {
        /* everything else says what it was: a status, a host error page, a dropped connection */
        final said = describeUploadError(e);
        logger.w('photo upload failed: $said');
        return UploadResult.failed(said);
      } finally {
        watch.cancel();
      }
    }
    final uploadType = uploadTypeFor(item.kind);
    /* a video is re-encoded on the phone before it is sent: the minutes are spent on the phone's
       uplink, not on the site, so a third of the bytes is a third of the wait */
    if (item.kind == 'video' || item.kind == 'reel') {
      if (mounted) setState(() => _uploadNote = tr('Preparing the video'));
      /* the plan comes from the link this session last measured: on a fast uplink the original
         goes as it is (a 34.8 MB clip reached storage in 1.27 s), on a slow one or before anything
         has been measured it is re-encoded to 720p, and nothing over 50 MB leaves uncompressed */
      final plan = planVideoUpload(bytes: await file.length(), mbps: lastUploadMbps);
      logger.w('video plan: $plan at ${lastUploadMbps.toStringAsFixed(1)} Mbps');
      final prepared = await prepareVideoForUpload(
        file,
        plan: plan,
        onProgress: (p) {
          if (!mounted) return;
          setState(() => _uploadNote =
              '${tr('Preparing the video')} · ${(p * 100).round()}%');
        },
      );
      logger.w('video prepare: ${prepared.summary}');
      if (prepared.compressed) {
        file = prepared.file;
        /* the queue and the background service send this file too, so a post handed off when the
           app is backgrounded does not quietly go back to the big original */
        item.preparedPath = prepared.file.path;
        if (mounted) {
          setState(() => _uploadNote =
              '${tr('Preparing the video')} · ${prepared.summary}');
        }
      }
      if (mounted) setState(() => _uploadNote = tr('Uploading the video'));
    }
    final hit = await checkUploaded(file, uploadType);
    if (hit != null && hit.found) {
      if (mounted) setState(() => _uploadNote = tr('Already uploaded, publishing instantly'));
      final poster = hit.thumbnail.isNotEmpty ? hit.thumbnail : await _uploadPoster(file);
      return UploadResult.done(hit.src, thumb: poster ?? '');
    }
    final seam = composerVideoUploader;
    if (seam != null) {
      /* test seam: the chunked upload is replaced, the queue around it is still the real one */
      try {
        return UploadResult.done(await seam(file, item.kind));
      } on String catch (m) {
        return UploadResult.failed(m);
      }
    }
    final length = await file.length();
    if (length <= 0) return UploadResult.failed(tr('Video upload failed'));
    /* the whole file straight to storage first: one PUT instead of eight trips through the host.
       A failure on this route still falls through to the host path, but the reason is kept: it is
       the only thing that can explain a slow send or a failed one to the person watching. */
    String? directNote;
    String? direct;
    try {
      direct = composerDirectUploader != null
          ? await composerDirectUploader!(file, item.kind, onProgress)
          : await uploadDirect(
              file: file,
              kind: uploadType,
              onProgress: onProgress,
              onNote: (note) {
                directNote = note;
                logger.w('direct upload skipped: $note');
              },
            );
    } on UploadTooLarge catch (e) {
      /* the site's own ceiling, in the site's own number: the person is told the limit and asked
         for a smaller file, and nothing is sent through the slow path to fail again there */
      return UploadResult.failed(tr('Video is too large for this site (limit %s MB). Choose a smaller file.')
          .replaceFirst('%s', '${e.capMb}'));
    }
    if (direct != null && direct.isNotEmpty) {
      final poster = await _uploadPoster(file);
      return UploadResult.done(direct, thumb: poster ?? '');
    }
    if (directNote != null && mounted) {
      /* the fast route is out and this file is going the long way: say so while it runs, so a
         slow upload looks slow rather than broken */
      setState(() => _uploadNote = tr('Sending through the slower route'));
    }
    try {
      final src = await uploadChunked(
        file: file,
        type: uploadType,
        /* The host reassembles pieces for `video` (measured 2026-12-30: 15,847,912 B in two parts,
           200/200, no .part files left behind). A 34.8 MB file on one request is a single thing
           that either lands or does not; in 8 MB pieces a dropped connection costs one piece
           instead of the whole clip. */
        chunkSize: length > 16 * 1024 * 1024 ? 8 * 1024 * 1024 : length,
        isCancelled: isCancelled,
        send: (body, path) => sendAPIRequest('data/upload', method: 'UPLOAD', rawBody: true, body: body, files: [path]),
        onProgress: (done, total) => onProgress(((done * length) / total).round(), length),
      );
      final poster = await _uploadPoster(file);
      return UploadResult.done(src, thumb: poster ?? '');
    } on UploadCancelled {
      return const UploadResult.cancelled();
    } on String catch (m) {
      return UploadResult.failed(_saidWithRoute(
          m == 'upload failed' || m == 'empty file' ? tr('Video upload failed') : m, directNote));
    } catch (e) {
      /* anything that is not the site answering in words: the row says what actually happened */
      final said = describeUploadError(e);
      logger.w('video upload failed: $said');
      return UploadResult.failed(_saidWithRoute(said, directNote));
    }
  }

  /// What the person sees when a file fails: what happened, and why the fast route was skipped.
  /// Both halves matter, because "the upload failed" on its own says nothing about which of the two
  /// routes was running or what the site said when it turned the first one down.
  String _saidWithRoute(String said, String? note) => note == null || note.trim().isEmpty
      ? said
      : '$said - ${tr('The fast route is unavailable')}';

  /// One queue item per chosen file. Whatever already finished stays finished, so a retry of one
  /// failed file never re-sends the ones that landed, and a file the person removed drops out.
  void _fillQueue() {
    final wanted = <String, String>{
      for (final f in _photos) f.path: 'photos',
      if (_video != null) _video!.path: _videoKind,
    };
    _uploads.items.removeWhere((i) => !wanted.containsKey(i.path));
    final queued = {for (final i in _uploads.items) i.path};
    final add = <UploadItem>[];
    var n = _uploads.items.length;
    for (final entry in wanted.entries) {
      if (queued.contains(entry.key)) continue;
      add.add(UploadItem(
        id: 'u${DateTime.now().microsecondsSinceEpoch}_${n++}',
        path: entry.key,
        name: entry.key.split(RegExp(r'[/\\]')).last,
        kind: entry.value,
      ));
    }
    if (add.isNotEmpty) _uploads.add(add);
  }

  /// Cancelling a file means that file is not in the post any more, so it leaves the composer too.
  void _cancelUpload(String id) {
    final item = _uploads.byId(id);
    if (item == null) return;
    _uploads.cancel(id);
    setState(() {
      if (item.isPhoto) {
        _photos.removeWhere((f) => f.path == item.path);
      } else if (_video?.path == item.path) {
        _video = null;
        _videoSeconds = null;
      }
    });
  }

  /// A retry of the file that failed, then the post finishes on its own without re-sending
  /// anything that already landed.
  Future<void> _retryUpload(String id) async {
    await _uploads.retry(id);
    if (!mounted || _uploads.hasFailure) return;
    if (!_busy) await _publish();
  }

  /// The publish call's body, built once so the app and the background service cannot disagree
  /// about what a post is.
  Map<String, dynamic> _publishBody({
    List<String> sources = const [],
    String? videoSource,
    String? thumbSource,
  }) =>
      {
        'message': _controller.text.trim(),
        /* written as a page when the app is speaking as one: the same field the comment and the
           message already carry */
        ...identityFields(),
        'privacy': _inSpace ? 'public' : _privacy, /* the server forces public inside a space */
        if (_inSpace) ...{'space_type': widget.spaceType, 'space_id': widget.spaceId},
        if (sources.isNotEmpty) 'photos': sources,
        if (_pollMode) 'poll_options': _pollOptions,
        if (videoSource != null) _videoKind: videoSource,
        if (videoSource != null && _videoKind == 'video') 'video_category': _catId,
        /* the length of the video he picked, in seconds, when it could be read: the site stores it
           on the post so nothing has to download the file later to know how long it is */
        if (_video != null && _videoKind == 'video' && _videoSeconds != null)
          'video_duration': '$_videoSeconds',
        if (videoSource != null && thumbSource != null) 'thumbnail': thumbSource,
        if (_feelAction != null && _feelValue != null)
          ...{'feeling_action': _feelAction, 'feeling_value': _feelValue},
        if (_albumCtl.text.trim().isNotEmpty && sources.isNotEmpty && !_inSpace)
          'album_title': _albumCtl.text.trim(),
        if (_colorId != 0 && _pattern != null) 'colored_pattern': _colorId,
        if (_schedAt != null) ...{'is_schedule': true, 'schedule_date': _utc(_schedAt!)},
        if (_canLocation && _locMode && _locCtl.text.trim().isNotEmpty)
          'location': _locCtl.text.trim(),
      };

  /// He left the app while files were still going. Android hands the rest to a foreground service,
  /// which keeps the upload and the post running without him; iOS has no equivalent, so the app
  /// says plainly that it will continue when he comes back.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _collectIosOutcome();
      return;
    }
    if (state != AppLifecycleState.paused && state != AppLifecycleState.hidden) return;
    /* a build with no foreground service leaves the upload where it is: it pauses with the app and
       the person finishes it when they come back */
    if (!kBackgroundUploadEnabled) return;
    if (!_busy || _handedOff) return;
    final left = _uploads.items.where((i) => i.isActive).toList();
    if (left.isEmpty) return;
    _handOff(left);
  }

  /// Back in the app: on iOS the files may have finished while it was asleep, and the post itself
  /// is published here, now.
  Future<void> _collectIosOutcome() async {
    if (!Platform.isIOS) return;
    final outcome = await takeIosUploadOutcome();
    if (outcome == null || !mounted) return;
    setState(() {
      _busy = false;
      _handedOff = false;
      _uploadNote = null;
      _error = outcome.ok ? null : outcome.message;
    });
    ScaffoldMessenger.of(context).showSnackBar(outcome.ok
        ? snackBarSuccess(tr('Posted'))
        : snackBarError(outcome.message));
    if (outcome.ok) ref.invalidate(feedProvider);
  }

  Future<void> _handOff(List<UploadItem> left) async {
    _handedOff = true;
    final headers = getSecureHeaders();
    headers['x-lang'] = await getSharedPref('x-lang') ?? appLanguageCode();
    headers['x-auth-token'] = await getSharedPref('x-auth-token') ?? '';
    final job = UploadJob(
      files: [
        for (final i in left)
          UploadJobFile(path: i.uploadPath, kind: i.kind, name: i.name),
      ],
      publish: _publishBody(),
      token: headers['x-auth-token'] ?? '',
      lang: headers['x-lang'] ?? '',
      headers: headers,
      videoKind: _videoKind,
    );
    final started = Platform.isIOS
        ? await startIosBackgroundUpload(job)
        : await startBackgroundUpload(job);
    if (!mounted) return;
    if (!started) {
      _handedOff = false;
      return;
    }
    for (final i in left) {
      _uploads.cancel(i.id);
    }
    ref.read(uploadActivityProvider.notifier).handedOff(Platform.isIOS
        ? tr('Continuing when you come back')
        : tr('Continuing in the background'));
    setState(() {
      _busy = false;
      _uploadNote = Platform.isIOS
          ? tr('Continuing when you come back')
          : tr('Continuing in the background');
    });
  }

  Future<void> _publish() async {
    if (!_canPost) return;
    if (_schedAt != null && !_schedAt!.isAfter(DateTime.now().add(const Duration(minutes: 1)))) {
      setState(() => _error = tr('Choose a time in the future'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      _fillQueue();
      /* the thin bar at the top of the app follows this job from any screen he navigates to */
      ref.read(uploadActivityProvider.notifier).begin(_uploads);
      await _uploads.start();
      if (!mounted) return;
      if (_uploads.hasFailure) {
        /* the failed file keeps its own row and its own retry; nothing is published until it lands */
        setState(() => _busy = false);
        return;
      }
      final sources = [
        for (final i in _uploads.items)
          if (i.isPhoto && i.state == UploadState.done && (i.src ?? '').isNotEmpty) i.src!,
      ];
      String? videoSource;
      String? thumbSource;
      final videoItems = _uploads.items
          .where((i) => !i.isPhoto && i.state == UploadState.done && (i.src ?? '').isNotEmpty)
          .toList();
      if (videoItems.isNotEmpty) {
        videoSource = videoItems.first.src;
        thumbSource = videoItems.first.thumb.isEmpty ? null : videoItems.first.thumb;
      }
      final response = await composerApi('feed/post/publish',
          method: 'POST',
          body: _publishBody(
            sources: sources,
            videoSource: videoSource,
            thumbSource: thumbSource,
          ));
      final code = response['statusCode'];
      if (code != 200) {
        final message = response['body']?['message']?.toString();
        if (message == 'audience_not_available') {
          /* the site no longer allows narrower audiences: nothing was posted; make the user choose again */
          setState(() => _audienceChoice = null); /* re-check before allowing another post */
          _loadModules();
          throw tr('Nothing was posted. The site changed its audience rules. Check the audience and tap Post again.');
        }
        if (code == 400 || code == 403 || code == 404) {
          throw (message ?? tr('Could not publish your post'));
        }
        /* 5xx and anything else: the post may exist now, so say so instead of "failed" */
        throw const _UnconfirmedPublish();
      }
      final data = response['body']?['data'];
      final pending = data?['pending_approval'] == true;
      final scheduled = _schedAt != null && data?['scheduled'] != false;
      /* a 200 is not the whole story for a video: the server accepts the post while it is still
         converting and answers processing=true, and nothing but the author's own view shows it
         until that clears. Say that instead of a plain success. */
      final processing = data is Map && isProcessingPost(Map<String, dynamic>.from(data));
      if (processing) {
        /* remember the real post id: a converting post answers 404 like a deleted one, and this is
           what lets the app tell "mine, still converting" from "gone" when it is opened */
        await ConvertingPosts.add(data is Map ? data['post_id']?.toString() : null);
        /* the site hides a converting post everywhere, its author included, so leave a placeholder
           on this device that disappears on its own once the real post shows up */
        /* the placeholder carries the speaker, not the account: a post written as a page that
           waits on the feed under the person's name says the wrong thing about who wrote it */
        final speaker = ref.read(speakingIdentityProvider);
        ref.read(pendingPostsProvider.notifier).add({
          'text_plain': _controller.text.trim(),
          'post_type': _video != null ? _videoKind : (_photos.isNotEmpty ? 'photos' : 'text'),
          'time': DateTime.now().toUtc().toString().split('.').first,
          'post_author_name': speaker.name,
          'post_author_picture': speaker.picture,
        });
      }
      ref.invalidate(feedProvider);
      if (!mounted) return;
      if (processing) _refreshSoon(ProviderScope.containerOf(context, listen: false));
      Navigator.of(context).pop(pending
          ? 'pending'
          : processing
              ? 'processing'
              : scheduled
                  ? 'scheduled'
                  : 'ok');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _uploadNote = null;
        /* a thrown message is a known refusal; anything else may have landed, so never call it a failure */
        _error = e is String ? e : tr('Not confirmed. Check your profile before posting again.');
      });
    }
  }

  /// The site's AI sheet, and its answer goes where the cursor is: the text the person already
  /// wrote is kept, and what the site wrote is added under it.
  Future<void> _openAi() async {
    final written = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const AiComposeSheet(),
    );
    if (!mounted || written == null) return;
    final text = written.trim();
    if (text.isEmpty) return;
    final current = _controller.text.trimRight();
    _controller.text = current.isEmpty ? text : '$current\n\n$text';
    _controller.selection = TextSelection.collapsed(offset: _controller.text.length);
    setState(() {});
  }

  Widget _opt(Key key, IconData icon, Color color, String label, VoidCallback? onTap, {bool selected = false, String? badge}) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      key: key,
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        width: 100,
        margin: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
        decoration: BoxDecoration(color: selected ? scheme.primaryContainer : null, borderRadius: BorderRadius.circular(10)),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(icon, color: onTap == null ? Colors.grey : color),
          const SizedBox(height: 4),
          Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: TextStyle(fontSize: 11, color: onTap == null ? Colors.grey : null)),
          if (badge != null) Text(badge, style: TextStyle(fontSize: 9, color: Theme.of(context).colorScheme.onSurfaceVariant)),
        ]),
      ),
    );
  }


  /// Inserts the site's tag shortcode `[user_name]` at the caret.
  /// The picker hands over the site's ready tag when it sends one; otherwise it is built from user_name.
  void _insertMention(String tag) {
    final text = _controller.text;
    final sel = _controller.selection;
    final at = (sel.start >= 0 && sel.start <= text.length) ? sel.start : text.length;
    final shortcode = tag.startsWith('[') ? tag : '[$tag]';
    final token = '$shortcode ';
    _controller.value = TextEditingValue(
      text: text.replaceRange(at, at, token),
      selection: TextSelection.collapsed(offset: at + token.length),
    );
  }

  Future<void> _pickMention() async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _MentionSheet(),
    );
    if (!mounted || picked == null || picked.isEmpty) return;
    _insertMention(picked);
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(userProvider);
    /* who this post will be written as, drawn from the same value the send uses */
    final speaking = ref.watch(speakingIdentityProvider);
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Create post')),
        leading: IconButton(icon: const Icon(Icons.close), onPressed: _busy ? null : () => Navigator.of(context).pop()),
        actions: [
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 12),
            child: FilledButton(
              onPressed: _canPost ? _publish : null,
              child: _busy
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : Text(tr('Post')),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Row(
                    children: [
                      CircleAvatar(
                        backgroundColor: Theme.of(context).colorScheme.primaryContainer,
                        backgroundImage: speaking.picture.isEmpty
                            ? null
                            : NetworkImage(speaking.picture),
                        /* no picture is a face not made yet, not an empty ring */
                        child: speaking.picture.isNotEmpty || speaking.name.isEmpty
                            ? null
                            : Text(speaking.name.characters.first.toUpperCase(),
                                style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: Theme.of(context).colorScheme.onPrimaryContainer)),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(speaking.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                            if (_inSpace)
                              Row(key: const ValueKey('space-chip'), children: [
                                Icon(Icons.public, size: 13, color: Theme.of(context).colorScheme.onSurfaceVariant),
                                const SizedBox(width: 4),
                                Flexible(
                                  child: Text(
                                    '${tr('Public')} · ${widget.spaceTitle ?? widget.spaceType}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
                                  ),
                                ),
                              ])
                            else
                            _audienceChoice == true
                                ? PopupMenuButton<String>(
                                    key: const ValueKey('audience-menu'),
                                    enabled: !_busy,
                                    initialValue: _privacy,
                                    onSelected: (v) => setState(() => _privacy = v),
                                    itemBuilder: (_) => [
                                      PopupMenuItem(value: 'public', child: Text(tr('Public'))),
                                      PopupMenuItem(value: 'friends', child: Text(tr('Friends'))),
                                      PopupMenuItem(value: 'me', child: Text(tr('Only me'))),
                                    ],
                                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                                      Icon(_privacy == 'public' ? Icons.public : _privacy == 'friends' ? Icons.group : Icons.lock, size: 13, color: Theme.of(context).colorScheme.onSurfaceVariant),
                                      const SizedBox(width: 4),
                                      Text(tr(_privacy == 'public' ? 'Public' : _privacy == 'friends' ? 'Friends' : 'Only me'), style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
                                      Icon(Icons.arrow_drop_down, size: 16, color: Theme.of(context).colorScheme.onSurfaceVariant),
                                    ]),
                                  )
                                : _audienceChoice == false
                                    ? Row(children: [
                                        Icon(Icons.public, size: 13, color: Theme.of(context).colorScheme.onSurfaceVariant),
                                        const SizedBox(width: 4),
                                        Text(tr('Public'), style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
                                      ])
                                    : InkWell(
                                        key: const ValueKey('audience-retry'),
                                        onTap: _modulesFailed ? _loadModules : null,
                                        child: Text(
                                          '${_privacy == 'public' ? '' : '${tr(_privacy == 'friends' ? 'Friends' : 'Only me')} · '}${_modulesFailed ? '${tr('Could not check audience options')} · ${tr('Retry')}' : tr('Checking audience options')}',
                                          style: TextStyle(fontSize: 12, color: _modulesFailed ? scheme.error : Colors.grey),
                                        ),
                                      ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (_patterns.isNotEmpty && _plainText)
                    SizedBox(
                      height: 44,
                      child: ListView(key: const ValueKey('pattern-row'), scrollDirection: Axis.horizontal, children: [
                        Padding(
                          padding: const EdgeInsetsDirectional.only(end: 8),
                          child: ChoiceChip(
                            key: const ValueKey('pattern-0'),
                            label: Text(tr('Plain')),
                            selected: _patternId == 0,
                            onSelected: _busy ? null : (_) => setState(() => _patternId = 0),
                          ),
                        ),
                        for (final x in _patterns)
                          Padding(
                            padding: const EdgeInsetsDirectional.only(end: 8),
                            child: InkWell(
                              key: ValueKey('pattern-${x['pattern_id']}'),
                              onTap: _busy ? null : () => setState(() => _patternId = int.tryParse('${x['pattern_id']}') ?? 0),
                              child: Container(
                                width: 40,
                                height: 40,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(width: 2, color: '${x['pattern_id']}' == '$_patternId' ? Colors.blue : Colors.transparent),
                                  gradient: x['type'] == 'image'
                                      ? null
                                      : LinearGradient(colors: [_hex(x['background_color_1'], Colors.blue), _hex(x['background_color_2'], Colors.purple)]),
                                  image: x['type'] == 'image' && '${x['background_image'] ?? ''}'.isNotEmpty
                                      ? DecorationImage(image: NetworkImage('${x['background_image']}'), fit: BoxFit.cover)
                                      : null,
                                ),
                              ),
                            ),
                          ),
                      ]),
                    ),
                  Container(
                    key: const ValueKey('composer-text-box'),
                    decoration: _pattern == null
                        ? null
                        : BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            gradient: _pattern!['type'] == 'image'
                                ? null
                                : LinearGradient(colors: [_hex(_pattern!['background_color_1'], Colors.blue), _hex(_pattern!['background_color_2'], Colors.purple)]),
                            image: _pattern!['type'] == 'image' && '${_pattern!['background_image'] ?? ''}'.isNotEmpty
                                ? DecorationImage(image: NetworkImage('${_pattern!['background_image']}'), fit: BoxFit.cover)
                                : null,
                          ),
                    padding: _pattern == null ? null : const EdgeInsets.all(16),
                    child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                    MentionSuggestions(controller: _controller),
                    TextField(
                    controller: _controller,
                    enabled: !_busy,
                    autofocus: true,
                    textAlign: _pattern == null ? TextAlign.start : TextAlign.center,
                    minLines: _pattern == null ? 4 : 6,
                    maxLines: null,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(hintText: tr("What's on your mind?"), border: InputBorder.none, enabledBorder: InputBorder.none, focusedBorder: InputBorder.none),
                    style: TextStyle(fontSize: _pattern == null ? 18 : 24, fontWeight: _pattern == null ? null : FontWeight.w700, color: _pattern == null ? null : _hex(_pattern!['text_color'], Colors.white)),
                  ),
                  ],
                  ),
                  ),
                  if (_schedOn && !_inSpace)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Row(children: [
                        OutlinedButton.icon(
                          key: const ValueKey('schedule-btn'),
                          onPressed: _busy ? null : _pickSchedule,
                          icon: const Icon(Icons.schedule, size: 18),
                          label: Text(_schedAt == null ? tr('Schedule') : DateFormat('y-MM-dd HH:mm').format(_schedAt!)),
                        ),
                        if (_schedAt != null)
                          IconButton(key: const ValueKey('schedule-clear'), onPressed: _busy ? null : () => setState(() => _schedAt = null), icon: const Icon(Icons.close, size: 18)),
                      ]),
                    ),
                  if (_photos.isNotEmpty)
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (var i = 0; i < _photos.length; i++)
                          Stack(children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Image.file(_photos[i], width: 100, height: 100, fit: BoxFit.cover),
                            ),
                            PositionedDirectional(
                              top: 2,
                              end: 2,
                              child: InkWell(
                                onTap: _busy ? null : () => setState(() => _photos.removeAt(i)),
                                child: const CircleAvatar(radius: 11, backgroundColor: Colors.black54, child: Icon(Icons.close, size: 14, color: Colors.white)),
                              ),
                            ),
                          ]),
                      ],
                    ),
                  if (_photos.isNotEmpty && _video == null && !_pollMode && !_inSpace)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: TextField(
                        key: const ValueKey('composer-album-title'),
                        controller: _albumCtl,
                        maxLength: 255,
                        decoration: InputDecoration(
                          labelText: tr('Album title (optional)'),
                          helperText: tr('Creates a new album with these photos'),
                          counterText: '',
                          border: const OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                  if (_feelAction != null && _feelValue != null)
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: InputChip(
                        key: const ValueKey('feeling-chip'),
                        label: Text(_feelLabel),
                        onDeleted: _busy ? null : () => setState(() {
                          _feelAction = null;
                          _feelValue = null;
                        }),
                      ),
                    ),
                  if (_locMode)
                    TextField(
                      key: const ValueKey('location-field'),
                      controller: _locCtl,
                      maxLength: 200,
                      enabled: !_busy,
                      decoration: InputDecoration(prefixIcon: const Icon(Icons.place_outlined), hintText: tr('Where are you?')),
                    ),
                  if (_pollMode)
                    Column(children: [
                      for (var i = 0; i < _pollCtl.length; i++)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: TextField(
                            key: ValueKey('poll-opt-$i'),
                            controller: _pollCtl[i],
                            enabled: !_busy,
                            maxLength: 255,
                            onChanged: (_) => setState(() {}),
                            decoration: InputDecoration(
                              labelText: '${tr('Option')} ${i + 1}',
                              counterText: '',
                              border: const OutlineInputBorder(),
                              suffixIcon: _pollCtl.length > 2 ? IconButton(icon: const Icon(Icons.close), onPressed: _busy ? null : () => setState(() => _pollCtl.removeAt(i).dispose())) : null,
                            ),
                          ),
                        ),
                      if (_pollCtl.length < 10)
                        Align(alignment: AlignmentDirectional.centerStart, child: TextButton.icon(onPressed: _busy ? null : () => setState(() => _pollCtl.add(TextEditingController())), icon: const Icon(Icons.add), label: Text(tr('Add option')))),
                    ]),
                  if (_video != null)
                    Container(
                      margin: const EdgeInsets.only(top: 8),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(color: scheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(10)),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          Icon(_videoKind == 'reel' ? Icons.movie_creation_outlined : Icons.videocam_outlined),
                          const SizedBox(width: 8),
                          Expanded(child: Text('${tr(_videoKind == 'reel' ? 'Reel' : 'Video')}: ${_video!.path.split('/').last}', maxLines: 1, overflow: TextOverflow.ellipsis)),
                          IconButton(icon: const Icon(Icons.close), onPressed: _busy ? null : () => setState(() => _video = null)),
                        ]),
                        if (_videoKind == 'video')
                          DropdownButton<int>(
                            key: const ValueKey('video-category'),
                            isExpanded: true,
                            hint: Text(tr('Select a category')),
                            value: _catId,
                            items: [for (final c in _cats) DropdownMenuItem<int>(value: c['id'] as int, child: Text(c['name'].toString()))],
                            onChanged: _busy ? null : (v) => setState(() => _catId = v),
                          ),
                        if (_uploadNote != null) Text(_uploadNote!, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                      ]),
                    ),
                  UploadQueueView(
                    queue: _uploads,
                    onCancel: _cancelUpload,
                    onRetry: _retryUpload,
                  ),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(_error!, style: TextStyle(color: scheme.error)),
                    ),
                ],
              ),
            ),
            const Divider(height: 1),
            SizedBox(
              height: 76,
              child: Stack(children: [
              NotificationListener<ScrollMetricsNotification>(
                onNotification: (_) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) _onTool();
                  });
                  return false;
                },
                child: ListView(
                controller: _toolCtl,
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                children: [
                  _opt(const ValueKey('pick-photo'), Icons.photo_library_outlined, const Color(0xFF45BD62), tr('Photo'), (_busy || _pollMode || _video != null || _photos.length >= _maxPhotos) ? null : _pick, badge: '${_photos.length}/$_maxPhotos'),
                  if (_feelActions.isNotEmpty)
                    _opt(const ValueKey('pick-feeling'), Icons.emoji_emotions_outlined, const Color(0xFFF7B928), tr('Feeling or activity'), _busy ? null : _pickFeeling),
                  if (_canLocation)
                    _opt(const ValueKey('pick-location'), Icons.place_outlined, const Color(0xFFF3425F), tr('Location'), _busy ? null : () => setState(() => _locMode = !_locMode), selected: _locMode),
                  if (_canPoll)
                    _opt(const ValueKey('pick-poll'), Icons.poll_outlined, const Color(0xFF1877F2), tr('Poll'), (_busy || _photos.isNotEmpty || _video != null) ? null : () => setState(() => _pollMode = !_pollMode), selected: _pollMode),
                  if (_canVideo)
                    _opt(const ValueKey('pick-video'), Icons.videocam_outlined, const Color(0xFFF3425F), tr('Video'), (_busy || _pollMode || _photos.isNotEmpty) ? null : () => _pickVideo('video')),
                  if (_canReel)
                    _opt(const ValueKey('pick-reel'), Icons.movie_creation_outlined, const Color(0xFFF7B928), tr('Reel'), (_busy || _pollMode || _photos.isNotEmpty) ? null : () => _pickVideo('reel')),
                  _opt(const ValueKey('pick-mention'), Icons.alternate_email, const Color(0xFF1877F2), tr('Tag friends'), _busy ? null : _pickMention),
                  /* the site writes posts with its AI routes; this is the app's door to them */
                  _opt(const ValueKey('pick-ai'), Icons.auto_awesome, const Color(0xFF7C4DFF), tr('Write with AI'), _busy ? null : _openAi),
                ],
              ),
              ),
              if (_cue)
              PositionedDirectional(
                end: 0,
                top: 0,
                bottom: 0,
                child: IgnorePointer(
                  key: const ValueKey('toolbar-cue'),
                  child: Container(
                    width: 22,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(gradient: LinearGradient(begin: AlignmentDirectional.centerEnd, end: AlignmentDirectional.centerStart, colors: [Theme.of(context).scaffoldBackgroundColor, Theme.of(context).scaffoldBackgroundColor.withValues(alpha: 0)])),
                    child: Icon(Icons.chevron_right, size: 18, color: Theme.of(context).colorScheme.onSurfaceVariant),
                  ),
                ),
              ),
              ]),
            ),
          ],
        ),
      ),
    );
  }
}

/// People search for tagging: typing a term asks the site and lists matching people.
/// Selecting one returns its user_name, which the composer inserts as `[user_name]`.
class _MentionSheet extends StatefulWidget {
  const _MentionSheet();

  @override
  State<_MentionSheet> createState() => _MentionSheetState();
}

class _MentionSheetState extends State<_MentionSheet> {
  final _ctl = TextEditingController();
  List<Map> _people = const [];
  bool _loading = false;
  bool _failed = false;
  int _seq = 0;

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  Future<void> _search(String term) async {
    final q = term.trim();
    final mine = ++_seq;
    if (q.isEmpty) {
      setState(() {
        _people = const [];
        _loading = false;
        _failed = false;
      });
      return;
    }
    setState(() {
      _loading = true;
      _failed = false;
    });
    Map<String, dynamic> r;
    try {
      r = await composerMentions('feed/mentions', {'term': q, 'limit': '20'});
    } catch (_) {
      r = const {'statusCode': 0};
    }
    if (!mounted || mine != _seq) return;
    final body = r['body'];
    final raw = body is Map ? (body['data'] ?? body) : body;
    final list = raw is List ? raw.whereType<Map>().toList() : <Map>[];
    setState(() {
      _people = list;
      _loading = false;
      _failed = r['statusCode'] != 200;
    });
  }

  /// The site sends a ready tag (`mention`) and a display name (`user_fullname`).
  /// Older answers carry only user_name/user_firstname/user_lastname, so both shapes are read.
  String _name(Map u) {
    final full = (u['user_fullname'] ?? '').toString();
    if (full.isNotEmpty) return decodeHtmlEntities(full);
    final n = (u['user_name'] ?? '').toString();
    if (n.isNotEmpty) return n;
    final joined = '${u['user_firstname'] ?? ''} ${u['user_lastname'] ?? ''}'.trim();
    return joined.isNotEmpty ? joined : '${u['user_id'] ?? ''}';
  }

  String _tag(Map u) {
    final m = (u['mention'] ?? '').toString();
    if (m.isNotEmpty) return m;
    final n = (u['user_name'] ?? '').toString();
    return n.isNotEmpty ? '[$n]' : '';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        minChildSize: 0.4,
        maxChildSize: 0.9,
        builder: (_, scrollCtl) => Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: TextField(
              key: const ValueKey('mention-search'),
              controller: _ctl,
              autofocus: true,
              onChanged: _search,
              decoration: InputDecoration(
                hintText: tr('Search for people'),
                prefixIcon: const Icon(Icons.search, size: 20),
                isDense: true,
              ),
            ),
          ),
          if (_loading) const Padding(padding: EdgeInsets.all(12), child: SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))),
          if (_failed && !_loading)
            Padding(padding: const EdgeInsets.all(12), child: Text(tr('Could not load'), style: TextStyle(color: scheme.error))),
          Expanded(
            child: ListView.builder(
              controller: scrollCtl,
              itemCount: _people.length,
              itemBuilder: (_, i) {
                final u = _people[i];
                final name = _name(u);
                final pic = (u['user_picture'] ?? '').toString();
                return ListTile(
                  key: ValueKey('mention-user-${u['user_id'] ?? i}'),
                  leading: CircleAvatar(backgroundImage: pic.startsWith('http') ? NetworkImage(pic) : null),
                  title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: (isTrue(u['user_verified']) || familyFlagOf(u))
                      ? Row(mainAxisSize: MainAxisSize.min, children: [
                          VerifiedMarks(
                              verified: isTrue(u['user_verified']),
                              family: familyFlagOf(u),
                              size: 14,
                              color: scheme.primary),
                          if (isTrue(u['user_verified'])) ...[
                            const SizedBox(width: 4),
                            Text(tr('Verified')),
                          ],
                        ])
                      : null,
                  onTap: () => Navigator.of(context).pop(_tag(u)),
                );
              },
            ),
          ),
        ]),
      ),
    );
  }
}

/// The publish answered with something that is neither success nor a refusal: the post may exist.
class _UnconfirmedPublish implements Exception {
  const _UnconfirmedPublish();
}
