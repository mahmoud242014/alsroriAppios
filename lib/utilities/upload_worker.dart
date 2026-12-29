import 'chunk_upload.dart' show describeUploadError, rawAnswer, uploadTypeFor, withAnswer;
import 'functions.dart' show uploadSourceOf;
import 'upload_job.dart';

/// One request to the site. Injected so the worker can be tested without a network, and so the
/// background isolate can hand it its own client.
typedef JobSend = Future<Map<String, dynamic>> Function(
  String endpoint, {
  Map<String, String>? fields,
  String? filePath,
  void Function(int sent, int total)? onProgress,
});

/// Whether the site already holds these bytes, so nothing is sent again.
typedef JobCheck = Future<UploadJobFile?> Function(UploadJobFile file);

/// Sends one video straight to storage, whole, and answers the stored source. Null means "use the
/// host path", which is what every failure on the direct route falls back to.
typedef JobDirect = Future<String?> Function(
    UploadJobFile file, void Function(int sent, int total)? onProgress,
    {void Function(String note)? onNote});

/// Runs a whole upload away from the screen: every file through the site's own upload route, then
/// the publish call, exactly as the composer would have done in the app.
///
/// Files go one at a time here on purpose. A background service is given a few minutes of grace and
/// a shared connection; sending several at once makes each one slower and makes a partial failure
/// harder to explain. The order of the finished sources follows the order he chose.
Future<UploadJobResult> runUploadJob(
  UploadJob job, {
  required JobSend send,
  JobCheck? check,
  JobDirect? direct,
  void Function(int index, int sent, int total)? onProgress,
  void Function(String note)? onNote,
}) async {
  final sources = <String>[];
  String? videoSource;
  var uploaded = 0;
  /* which route each video actually took, and why the fast one was skipped when it was: a row that
     says only "the upload failed" leaves the next person guessing which of the two was running */
  final directNotes = <String>[];
  var wentDirect = false;
  /* what the row says about the route, in one line */
  String routeLine() {
    /* only a job with a video has two routes to tell apart */
    if (job.files.every((f) => f.isPhoto)) return '';
    if (wentDirect) return 'sent straight to storage';
    if (directNotes.isEmpty) return 'sent through the site\'s upload route';
    return 'sent through the site\'s upload route; the direct route was skipped: '
        '${directNotes.join(' | ')}';
  }
  for (var i = 0; i < job.files.length; i++) {
    final file = job.files[i];
    final held = check == null ? null : await check(file);
    if (held != null) {
      /* the site already has these bytes: nothing to send, and the post can reference them */
      onNote?.call('already uploaded');
      if (held.isPhoto) {
        sources.add(held.path);
      } else {
        videoSource = held.path;
      }
      uploaded++;
      continue;
    }
    /* the site's handler has no `reel` type: a reel goes up as video, and its post type stays
       whatever the publish body says */
    final uploadType = uploadTypeFor(file.kind);
    final sendable = uploadType == file.kind
        ? file
        : UploadJobFile(path: file.path, kind: uploadType, name: file.name);
    if (!file.isPhoto && direct != null) {
      /* one PUT to storage instead of the whole file through the host; when it fails the reason is
         kept and travels with the row if the host path then fails too */
      try {
        final src = await direct(sendable, (sent, total) => onProgress?.call(i, sent, total),
            onNote: directNotes.add);
        if (src != null && src.isNotEmpty) {
          wentDirect = true;
          videoSource = src;
          uploaded++;
          continue;
        }
      } catch (_) {
        onNote?.call('direct upload failed, sending through the host');
      }
    }
    Map<String, dynamic> up;
    try {
      up = await send(
        'data/upload',
        fields: <String, String>{
          'type': uploadType,
          'handle': file.isPhoto ? 'x-image' : 'publisher-$uploadType',
          'multiple': 'false',
          'name': file.name,
          'guid': _guid(file, i),
        },
        filePath: file.path,
        onProgress: (sent, total) => onProgress?.call(i, sent, total),
      );
    } catch (e) {
      /* a dropped connection or a host error page is a reason, not a bare "upload failed" */
      return UploadJobResult(
        ok: false,
        message: describeUploadError(e),
        uploaded: uploaded,
      );
    }
    /* the caller's seam hands `data` back directly; a raw site answer carries the path as plain
       text inside `body`. The shared reader takes every shape, so a plain-text 200 is success. */
    final data = up['data'] ?? uploadSourceOf(up);
    if (up['statusCode'] != 200 || data == null) {
      final said = (up['message'] ?? '').toString().trim();
      /* the answer itself travels with the failure: "HTTP 500" alone costs a round trip to
         diagnose, and the body is what says which check refused the piece */
      final head = said.isEmpty ? 'upload failed' : said;
      return UploadJobResult(
        ok: false,
        message: withAnswer(withAnswer(head, rawAnswer(up)), routeLine()),
        uploaded: uploaded,
      );
    }
    if (file.isPhoto) {
      sources.add(data.toString());
    } else {
      videoSource = data.toString();
    }
    uploaded++;
  }
  final body = <String, dynamic>{
    ...job.publish,
    if (sources.isNotEmpty) 'photos': sources,
    if (videoSource != null) job.videoKind: videoSource,
  };
  Map<String, dynamic> res;
  try {
    res = await send('feed/post/publish', fields: _asFields(body));
  } catch (e) {
    return UploadJobResult(
      ok: false,
      message: describeUploadError(e),
      uploaded: uploaded,
    );
  }
  if (res['statusCode'] != 200) {
    final said = (res['message'] ?? '').toString().trim();
    final head = said.isEmpty ? 'the post did not go through' : said;
    return UploadJobResult(
      ok: false,
      message: withAnswer(withAnswer(head, rawAnswer(res)), routeLine()),
      uploaded: uploaded,
    );
  }
  return UploadJobResult(
    ok: true,
    message: '',
    published: true,
    uploaded: uploaded,
  );
}

/// A guid per file, so two files in one job can never collide on the site's chunk bookkeeping.
String _guid(UploadJobFile file, int index) {
  final now = DateTime.now().microsecondsSinceEpoch;
  return 'bg${now}_$index';
}

/// The publish body is JSON; the sender takes string fields, so the caller's own encoder decides
/// how a nested value travels. Keys stay as they are.
Map<String, String> _asFields(Map<String, dynamic> body) {
  final out = <String, String>{};
  body.forEach((k, v) {
    if (v == null) return;
    out[k] = v is List ? v.join(',') : v.toString();
  });
  return out;
}
