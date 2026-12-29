import 'package:flutter/foundation.dart';

/// Where one file in the queue stands.
enum UploadState { queued, uploading, done, failed, cancelled }

/// One file on its way to the site.
///
/// The queue owns the numbers a screen draws, so a file that fails keeps its own error and its own
/// retry instead of taking the whole post down with it.
class UploadItem {
  UploadItem({
    required this.id,
    required this.path,
    required this.name,
    required this.kind,
    this.bytes = 0,
  });

  /// Stable for the life of the composer: a retry runs the same item, not a new one.
  final String id;

  /// Local path of the file being sent.
  final String path;

  /// What the person recognises it by (the file's own name).
  final String name;

  /// The site's upload type: photos, video, reel, audio.
  final String kind;

  /// The file that should actually be sent, when the runner made a smaller copy of it (a video the
  /// phone re-encoded before upload). Null means [path] is what goes.
  String? preparedPath;

  /// What to send: the prepared copy when there is one, the picked file otherwise.
  String get uploadPath => preparedPath ?? path;

  /// Bytes the request will carry, when known. Zero until the runner reports it.
  int bytes;
  int sent = 0;

  UploadState state = UploadState.queued;

  /// The stored source the publish call references, once the site has it.
  String? src;

  /// The poster frame the site (or the app) made, when it has one.
  String thumb = '';

  /// What went wrong on this file, in the account's language.
  String? error;

  bool get isPhoto => kind == 'photos';
  bool get isActive =>
      state == UploadState.queued || state == UploadState.uploading;
  double get fraction =>
      bytes <= 0 ? 0 : (sent / bytes).clamp(0.0, 1.0).toDouble();
  int get percent => (fraction * 100).round();
}

/// What a runner answers for one file.
class UploadResult {
  const UploadResult.done(this.src, {this.thumb = ''})
      : ok = true,
        error = null,
        cancelled = false;
  const UploadResult.failed(this.error)
      : ok = false,
        src = null,
        thumb = '',
        cancelled = false;
  const UploadResult.cancelled()
      : ok = false,
        src = null,
        thumb = '',
        error = null,
        cancelled = true;

  final bool ok;
  final bool cancelled;
  final String? src;
  final String thumb;
  final String? error;
}

/// Sends one file. [onProgress] carries bytes already handed to the connection and the total;
/// [isCancelled] is checked between pieces so a long chunked upload can stop promptly.
typedef UploadRunner = Future<UploadResult> Function(
  UploadItem item, {
  required void Function(int sent, int total) onProgress,
  required bool Function() isCancelled,
});

/// The queue behind an upload screen: what is waiting, what is going, what finished, what failed.
///
/// One file at a time by default, so a slow connection is not split across files and each file's
/// percentage means something. [concurrency] above one sends that many photos side by side.
class UploadQueue extends ChangeNotifier {
  UploadQueue({required this.run, this.concurrency = 1});

  final UploadRunner run;
  final int concurrency;

  final List<UploadItem> items = [];
  final Set<String> _cancelRequested = {};
  bool _running = false;

  /// Files to send. Adding never starts them: [start] does, so a screen can show the whole list
  /// first and then begin.
  void add(Iterable<UploadItem> more) {
    items.addAll(more);
    notifyListeners();
  }

  UploadItem? byId(String id) {    for (final it in items) {
      if (it.id == id) return it;
    }
    return null;
  }

  bool get isRunning => _running;
  bool get isEmpty => items.isEmpty;
  int get pending => items.where((i) => i.isActive).length;
  bool get hasFailure => items.any((i) => i.state == UploadState.failed);

  /// Every file the site now holds, in the order they were queued.
  List<String> get sources => [
        for (final i in items)
          if (i.state == UploadState.done && (i.src ?? '').isNotEmpty) i.src!,
      ];

  /// A queued or finished file that is no longer wanted. A queued file stops here; one already
  /// sending stops at its next piece and is reported cancelled, never as a failure.
  void cancel(String id) {
    final it = byId(id);
    if (it == null) return;
    if (!it.isActive) return;
    _cancelRequested.add(id);
    if (it.state == UploadState.queued) it.state = UploadState.cancelled;
    notifyListeners();
  }

  /// Runs everything queued, [concurrency] at a time, and returns when nothing is left active.
  Future<void> start() async {
    if (_running) return;
    _running = true;
    notifyListeners();
    try {
      while (true) {
        final queued = items.where((i) => i.state == UploadState.queued).toList();
        if (queued.isEmpty) break;
        final List<UploadItem> batch;
        final photos = queued.where((i) => i.isPhoto).toList();
        if (photos.isNotEmpty) {
          /* photos go side by side: several small files finish sooner together than in a line,
             and every row still carries its own bar. The order of the finished sources follows
             the order the person chose, not the order they happened to finish. */
          batch = photos.take(concurrency).toList();
        } else {
          /* a video or a voice note goes alone: it is chunked by guid, and splitting the
             connection across two of them would slow both down for nothing */
          batch = [queued.first];
        }
        await Future.wait(batch.map(_one));
      }
    } finally {
      _running = false;
      notifyListeners();
    }
  }

  /// Sends one failed file again, keeping every file that already finished.
  Future<void> retry(String id) async {
    final it = byId(id);
    if (it == null) return;
    if (it.state != UploadState.failed && it.state != UploadState.cancelled) {
      return;
    }
    it
      ..state = UploadState.queued
      ..error = null
      ..sent = 0;
    _cancelRequested.remove(id);
    notifyListeners();
    await start();
  }

  Future<void> _one(UploadItem it) async {
    it
      ..state = UploadState.uploading
      ..error = null
      ..sent = 0;
    notifyListeners();
    UploadResult r;
    try {
      r = await run(
        it,
        onProgress: (sent, total) {
          if (total > 0) it.bytes = total;
          it.sent = sent;
          notifyListeners();
        },
        isCancelled: () => _cancelRequested.contains(it.id),
      );
    } catch (e) {
      r = UploadResult.failed(e is String ? e : null);
    }
    if (_cancelRequested.contains(it.id) || r.cancelled) {
      it.state = UploadState.cancelled;
    } else if (r.ok && (r.src ?? '').isNotEmpty) {
      it
        ..state = UploadState.done
        ..src = r.src
        ..thumb = r.thumb
        ..sent = it.bytes;
    } else {
      it
        ..state = UploadState.failed
        ..error = r.error;
    }
    notifyListeners();
  }
}
