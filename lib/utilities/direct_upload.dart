import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'chunk_upload.dart' show UploadRejected, describeUploadError, rawAnswer, rawAnswerLimit;
import 'functions.dart' show sendAPIRequest;
import 'upload_dedupe.dart' show sha256OfFile;

/// The site's own ceiling on this route, from the mint answer's `max_size`. It is thrown rather
/// than swallowed: a file the site will never take must not fall through to the slow path and come
/// back later as a vague "upload failed". The number belongs to the site, never to the app.
class UploadTooLarge implements Exception {
  final int cap;
  final int size;
  const UploadTooLarge(this.cap, this.size);
  int get capMb => (cap / (1024 * 1024)).floor();
  @override
  String toString() => 'file is $size bytes, the site allows $cap';
}

/// The site's direct-to-storage route: ask for a signed URL, PUT the whole file straight to the
/// bucket, then confirm. The site measured 20 MB at 66 s through the host against 2.7 s this way.
///
/// Nothing here is allowed to fail a post. Every step that goes wrong is logged and answered with
/// null, and the caller sends the file through the host path exactly as it did before.

/// Mint answers that will not change this session: a 4xx with a body is the site saying this file
/// will not go direct. Paying a doomed mint round-trip on every file is part of why an upload feels
/// broken, and a silent fallback that repeats forever is the other part. A refusal that could pass
/// on a retry (401, 408, 429, or anything 5xx) is never remembered.
///
/// The key is the kind **and the extension**, not the kind alone: a reel picked as `.mov` that the
/// site will not take used to make every later `.mp4` reel this session skip the fast route and go
/// the slow way through the host, which is what made uploads feel broken after one bad file.
final Map<String, String> _refusedMint = {};

/// Test seam: forget what this session learned about refused mints.
void resetDirectRefusals() => _refusedMint.clear();

/// The file's extension, lower case, as the site tests the type against.
String directExtOf(String name) {
  final base = name.split(RegExp(r'[/\\]')).last;
  final dot = base.lastIndexOf('.');
  return dot > 0 && dot < base.length - 1 ? base.substring(dot + 1).toLowerCase() : '';
}

/// Whether a mint answer is the kind that will keep failing, so it is worth remembering.
bool permanentMintRefusal(int code) =>
    code >= 400 && code < 500 && code != 401 && code != 408 && code != 429;

/// One request to the site (mint or confirm). Injected so the flow can be tested without a network.
typedef DirectCall = Future<Map<String, dynamic>> Function(String endpoint, Map<String, String> body);

/// The whole-file PUT to the signed address. Injected for the same reason.
typedef DirectPut = Future<void> Function(
  String url,
  File file,
  String mime, {
  void Function(int sent, int total)? onProgress,
  Duration timeout,
  String? disposition,
});

/// Where the site's own endpoints live, so a test can answer them without a network.
///
/// Form-encoded, not JSON: the site's JSON parser skips every URL containing "data/upload", so a
/// JSON body arrives as an empty $_POST and mint answers 400 "The file type is not valid or not
/// supported". X-Requested-With is what makes the route answer JSON at all instead of an HTML page.
Future<Map<String, dynamic>> Function(String endpoint, Map<String, String> body) directCall =
    (endpoint, body) => sendAPIRequest(
          endpoint,
          method: 'POST',
          body: body,
          form: true,
          headers: const {'X-Requested-With': 'XMLHttpRequest'},
        );

/// A plain PUT of the file's own bytes.
///
/// `Content-Type` is the mint's own `mime` and it has to be there: the site's confirm reads the
/// stored object's type back from R2 and refuses an object that arrived with none. Nothing else is
/// added: the site's signature stopped covering `content-disposition`, and a header it did not sign
/// is the fastest way to a 403 SignatureDoesNotMatch.
///
/// [clientFactory] is a test seam; the real flow uses its own client.
Future<void> putWholeFile(
  String url,
  File file,
  String mime, {
  void Function(int sent, int total)? onProgress,
  Duration timeout = const Duration(minutes: 10),
  http.Client Function()? clientFactory,
  /// The value the site's mint asked for, when it asks for one.
  String? disposition,
}) async {
  final total = await file.length();
  final client = (clientFactory ?? http.Client.new)();
  try {
    final request = http.StreamedRequest('PUT', Uri.parse(url));
    request.headers['Content-Type'] = mime;
    /* Only what the signature covers. A presigned address refuses a header it did not sign with a
       403 after the whole file has travelled, so a header the site wants (its own mint asks for
       `Content-Disposition: inline`) is sent when the mint says so and never on a guess. */
    final extra = disposition == null ? const <String, String>{} : {'Content-Disposition': disposition};
    request.headers.addAll(extra);
    request.contentLength = total;
    var sent = 0;
    final pumping = request.sink.addStream(file.openRead().map((chunk) {
      sent += chunk.length;
      onProgress?.call(sent, total);
      return chunk;
    })).then((_) => request.sink.close());
    http.StreamedResponse response;
    try {
      response = await client.send(request).timeout(timeout);
    } catch (_) {
      /* the send never completed: close the pipe so nothing is left dangling */
      unawaited(pumping.catchError((_) {}));
      rethrow;
    }
    await pumping;
    /* the body is kept, not drained away: on a refusal it is the only thing that says which check
       the storage turned down, and it travels with the failure */
    final answer = await response.stream.bytesToString();
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final said = answer.replaceAll(RegExp(r'\s+'), ' ').trim();
      final cut =
          said.length > rawAnswerLimit ? '${said.substring(0, rawAnswerLimit)}...' : said;
      throw UploadRejected('the storage answered ${response.statusCode}',
          raw: cut.isEmpty ? '' : 'HTTP ${response.statusCode}: $cut');
    }
  } finally {
    client.close();
  }
}

/// The file's name as the site expects it: the extension is what it tests the type against.
String directName(File file, String kind) {
  final base = file.path.split(RegExp(r'[/\\]')).last;
  final dot = base.lastIndexOf('.');
  final ext = dot > 0 && dot < base.length - 1 ? base.substring(dot + 1).toLowerCase() : 'mp4';
  return 'direct_${DateTime.now().millisecondsSinceEpoch}.$ext';
}

/// The stored source for [file], or null when the direct route is not usable right now.
///
/// [onNote] carries a one-line reason for the log; the person is never shown one, because the host
/// path takes over silently.
Future<String?> uploadDirect({
  required File file,
  required String kind,
  String? name,
  DirectCall? call,
  DirectPut? put,
  void Function(String note)? onNote,
  void Function(int sent, int total)? onProgress,
  Duration putTimeout = const Duration(minutes: 10),
}) async {
  final ask = call ?? directCall;
  final send = put ?? putWholeFile;
  /* where the time went, in the log: a slow upload that says only "slow" leaves the next person
     guessing which of the three steps is the one taking the minutes */
  final watch = Stopwatch()..start();
  try {
    final said0 = name ?? directName(file, kind);
    final refusalKey = '$kind|${directExtOf(said0)}';
    final known = _refusedMint[refusalKey];
    if (known != null) {
      onNote?.call('mint: refused earlier this session for $refusalKey: $known');
      return null;
    }
    final size = await file.length();
    if (size <= 0) return null;
    final sha = await sha256OfFile(file);
    onNote?.call('hash: ${size}B took ${watch.elapsedMilliseconds}ms');
    watch.reset();
    final mint = await ask('data/upload/direct/mint', <String, String>{
      'kind': kind,
      'handle': 'publisher-$kind',
      'name': said0,
      'size': '$size',
      'sha256': sha,
    });
    final mintCode = mint['statusCode'];
    if (mintCode != 200) {
      final said = rawAnswer(mint);
      if (mintCode is int && permanentMintRefusal(mintCode)) _refusedMint[refusalKey] = said;
      onNote?.call('mint: refused in ${watch.elapsedMilliseconds}ms: $said');
      return null;
    }
    onNote?.call('mint: answered in ${watch.elapsedMilliseconds}ms');
    final body = mint['body'];
    final data = body is Map ? body['data'] : null;
    if (data is! Map) {
      onNote?.call('mint: answered without a data block');
      return null;
    }
    final url = (data['url'] ?? '').toString();
    final key = (data['key'] ?? '').toString();
    final mime = (data['mime'] ?? '').toString();
    /* the site says whether its signed address wants a disposition; absent means it did not sign
       one, and sending it anyway is a 403 after the upload has already travelled */
    final disposition = (data['content_disposition'] ?? data['disposition'] ?? '').toString().trim();
    if (url.isEmpty || key.isEmpty || mime.isEmpty) {
      onNote?.call('mint: answered without url, key or mime');
      return null;
    }
    final cap = int.tryParse('${data['max_size'] ?? 0}') ?? 0;
    if (cap > 0 && size > cap) {
      /* the site said what it takes; going on would only fail later and less clearly */
      throw UploadTooLarge(cap, size);
    }
    watch.reset();
    /* one retry, and only for a connection that dropped: a phone on a moving network loses a 15 MB
       PUT far more often than a small one, and the storage's own refusal is never retried. */
    try {
      await send(url, file, mime,
          onProgress: onProgress,
          timeout: putTimeout,
          disposition: disposition.isEmpty ? null : disposition);
    } on UploadRejected catch (e) {
      /* A 403 from a signed address is the storage refusing a header it did not sign. The site's
         own mint asks for `Content-Disposition: inline`; when the answer does not say so and the
         address refuses the body anyway, one retry with inline settles it instead of dropping the
         file to the slow route on a guess. */
      final refused = e.message.contains('403') || e.raw.contains('403');
      if (disposition.isNotEmpty || !refused) rethrow;
      onNote?.call('put: 403 without a disposition, retrying once with inline');
      watch.reset();
      await send(url, file, mime,
          onProgress: onProgress,
          timeout: putTimeout,
          disposition: 'inline');
    } catch (e) {
      if (e is UploadRejected) rethrow;
      onNote?.call('put: failed after ${watch.elapsedMilliseconds}ms (${describeUploadError(e)}), retrying once');
      watch.reset();
      await send(url, file, mime,
          onProgress: onProgress,
          timeout: putTimeout,
          disposition: disposition.isEmpty ? null : disposition);
    }
    onNote?.call('put: ${size}B took ${watch.elapsedMilliseconds}ms');
    final confirm = await ask('data/upload/direct/confirm', <String, String>{
      'key': key,
      'size': '$size',
      'sha256': sha,
    });
    if (confirm['statusCode'] != 200) {
      onNote?.call('confirm: refused in ${watch.elapsedMilliseconds}ms: ${rawAnswer(confirm)}');
      return null;
    }
    final stored = confirm['body'];
    final out = stored is Map ? stored['data'] : null;
    final src = out is Map ? (out['src'] ?? '').toString() : '';
    if (src.isEmpty) {
      onNote?.call('confirm: answered without a source');
      return null;
    }
    return src;
  } on UploadTooLarge {
    rethrow;
  } catch (e) {
    onNote?.call('direct: failed: ${describeUploadError(e)}');
    return null;
  }
}

/// Whether the reply's mime is one a PUT can carry. Kept here so a test can check the shape without
/// reaching the network.
String directMimeOf(Map data) => (data['mime'] ?? '').toString();

/// The JSON body the site sends, as a map, for a caller holding the raw text.
Map<String, dynamic>? parseDirectReply(String raw) {
  try {
    final d = jsonDecode(raw);
    return d is Map<String, dynamic> ? d : null;
  } catch (_) {
    return null;
  }
}
