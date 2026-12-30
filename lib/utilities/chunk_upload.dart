import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'functions.dart' show getGUID, uploadSourceOf;

typedef ChunkSender = Future<Map> Function(Map<String, String> body, String chunkPath);

/// Thrown when a file is cancelled while it is still sending. A cancellation is not a failure: the
/// screen says the file was cancelled and offers to send it again, without calling the site broken.
class UploadCancelled implements Exception {
  const UploadCancelled();
  @override
  String toString() => 'upload cancelled';
}

/// A refusal that came back as an answer: the site (or the host in front of it) said no in words.
/// Asking again cannot change it, so it is never retried.
class UploadRejected implements Exception {
  final String message;
  /// The answer that produced this refusal, cut to [rawAnswerLimit] characters, so a failure that
  /// came back with words the app does not know how to read still shows what the site actually
  /// sent. Empty when there is no answer to show (a dropped connection has none).
  final String raw;
  const UploadRejected(this.message, {this.raw = ''});
  @override
  String toString() => message;
}

/// A failure's own words, with the site's answer under them when that answer says anything the
/// words do not already say. When the answer repeats the message there is nothing to add, so the
/// row stays one line.
String withAnswer(String message, String raw) {
  if (raw.isEmpty) return message;
  final body = raw.replaceFirst(RegExp(r'^HTTP \d+:\s*'), '').trim();
  /* an empty answer, a bare {} or the message itself inside a JSON wrapper says nothing the
     message does not already say */
  const saysNothing = {'', '{}', '[]', 'null', '""'};
  if (saysNothing.contains(body) || message.contains(body) || body.contains(message)) {
    return message;
  }
  return '$message\n\n$raw';
}

/// How much of an answer travels with a failure. Enough for a JSON error body or a host's error
/// page, short enough to read in an upload row.
const int rawAnswerLimit = 500;

/// The site's answer, as one short line, for the failure text.
///
/// A failure that says only "HTTP 500" costs a whole round trip to diagnose: the body usually says
/// which check refused the piece. The whole answer is never kept, only its first
/// [rawAnswerLimit] characters, and only on the failure path.
String rawAnswer(Map up, {int limit = rawAnswerLimit}) {
  final code = up['statusCode'];
  final body = up['body'];
  String text;
  if (body is Map || body is List) {
    try {
      text = jsonEncode(body);
    } catch (_) {
      text = body.toString();
    }
  } else if (body != null) {
    text = body.toString();
  } else {
    text = (up['raw'] ?? up['message'] ?? '').toString();
  }
  text = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (text.length > limit) text = '${text.substring(0, limit)}...';
  final head = code == null ? '' : 'HTTP $code: ';
  if (text.isEmpty) return code == null ? '' : 'HTTP $code';
  return '$head$text';
}

/// Why a file could not be sent, in words the upload row can show.
///
/// The row used to fall back to a bare "upload failed" for anything that was not a plain string,
/// which meant a dropped connection, a host error page or a stalled piece all looked identical and
/// told nobody anything. Everything the app knows about the failure comes out here instead.
/// The site's refusal, said in words that name what it actually means.
///
/// `Invalid file name` is what the handler answers when a required field of the upload contract is
/// missing, and the app sends all five (`name`, `guid`, `type`, `handle`, `multiple`) on both
/// routes. A person reading the row cannot tell that from a bad file, so the refusal says where it
/// came from and what the app had already sent.
String clarifyUploadRefusal(String message) {
  final said = message.trim();
  if (said.toLowerCase() == 'invalid file name') {
    return 'the site refused the upload contract (it answers "Invalid file name" when a field is '
        'missing, and this upload carried name, guid, type, handle and multiple)';
  }
  return said;
}

String describeUploadError(Object? error) {
  if (error == null) return 'upload failed';
  if (error is UploadRejected) {
    return withAnswer(clarifyUploadRefusal(error.message), error.raw);
  }
  if (error is String) return error;
  if (error is UploadCancelled) return 'upload cancelled';
  if (error is TimeoutException) {
    final s = error.duration?.inSeconds;
    return s == null ? 'the site stopped answering' : 'the site stopped answering for ${s}s';
  }
  if (error is SocketException) {
    final detail = (error.osError?.message ?? error.message).trim();
    return detail.isEmpty ? 'the connection dropped' : 'the connection dropped ($detail)';
  }
  if (error is http.ClientException) {
    final detail = error.message.trim();
    return detail.isEmpty ? 'the connection dropped' : 'the connection dropped ($detail)';
  }
  if (error is FileSystemException) {
    final detail = (error.osError?.message ?? error.message).trim();
    return detail.isEmpty ? 'the file could not be read' : 'the file could not be read ($detail)';
  }
  return '${error.runtimeType}: $error';
}

/// The stored path the site answers with, when its answer carries one.
///
/// The site answers with the path as plain text; a wrapped answer is read too. One reader for every
/// upload path, so a plain-text 200 can never be mistaken for a failure.
String _sourceOf(Map up) => uploadSourceOf(up) ?? '';

/// The site's own words for a refusal, when its answer carries any.
String _said(Map up) {
  final body = up['body'];
  if (body is Map) {
    final m = body['message'] ?? body['error'];
    if (m != null) {
      final s = m.toString().trim();
      if (s.isNotEmpty) return s;
    }
  }
  return '';
}

/// The site's upload handler answers a refusal with HTTP 200 and a modal callback instead of an
/// error status: {"callback":"modal('#modal-error', {title: 'Error', message: '…'})"}. A 200 that
/// carries a callback is a refusal, and the reason inside it is the only thing that says why a
/// piece did not land - "Something wrong with upload! Is 'upload_max_filesize' set correctly?" is
/// exactly that shape. Reading it as success counted a rejected piece as uploaded and left the
/// file broken with nothing to show for it.
String siteCallbackRefusal(Map up) {
  final body = up['body'];
  if (body is! Map) return '';
  final raw = body['callback'];
  if (raw == null) return '';
  final text = raw.toString();
  final match = RegExp(r"message\s*:\s*'([^']*)'").firstMatch(text) ??
      RegExp(r'message\s*:\s*"([^"]*)"').firstMatch(text);
  final reason = _unescapeHtml((match?.group(1) ?? '').trim());
  return reason.isEmpty ? 'the site refused this piece' : reason;
}

String _unescapeHtml(String s) => s
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&#39;', "'")
    .replaceAll('&amp;', '&');

/// The upload type the site understands for a kind the app uses.
///
/// The site's upload handler knows exactly six types: photos, avatar, cover, video, audio, file.
/// A reel is one of its own post types, not an upload type, so a reel has to go up as `video` -
/// sending `reel` is refused by the handler itself ("The file type is not valid or not supported")
/// before the size or the account is ever looked at, which is why every reel upload failed.
String uploadTypeFor(String kind) => kind == 'reel' ? 'video' : kind;

/// Uploads [file] through the site's data/upload handler in [chunkSize] pieces.
/// Only the last chunk's response carries the stored source, which is returned.
/// [send] performs one request (injected so the loop can be tested without a network).
///
/// One piece failing no longer costs the whole file: a dropped connection, a timeout or a host
/// error page is retried up to [attempts] times with a widening pause, while a refusal that came
/// back as an answer (a 4xx carrying the site's message) stops immediately.
Future<String> uploadChunked({
  required File file,
  required String type,
  required ChunkSender send,
  /* One request for the whole file. The site's data/upload handler answers a whole file - a 20 MB
     upload in the `file` field with `multiple` comes back 200 - but it has no idea what a chunk is:
     it stores what it is given and the last piece is what it calls the file. Sending a 15 MB reel
     as eight 2 MB pieces made each piece a file of its own and the handler answered 400/500, which
     is the upload failure the owner reported. Chunking stays here for the day the handler says it
     accepts pieces, but the default is one request. */
  int chunkSize = 512 * 1024 * 1024,
  String Function()? guidFn,
  Directory? tempDir,
  void Function(int done, int total)? onProgress,
  bool Function()? isCancelled,
  int attempts = 3,
  Duration pieceTimeout = const Duration(seconds: 150),
  Duration retryDelay = const Duration(milliseconds: 500),
  void Function(int chunkIndex, int attempt, Object? error)? onPieceRetry,
}) async {
  final len = await file.length();
  if (len == 0) throw 'empty file';
  final total = (len / chunkSize).ceil();
  final guid = (guidFn ?? getGUID)();
  final ext = file.path.contains('.') ? file.path.split('.').last.toLowerCase() : 'mp4';
  final name = 'post_${DateTime.now().millisecondsSinceEpoch}.$ext';
  final dir = tempDir ?? Directory.systemTemp;
  final raf = await file.open();
  try {
    for (var i = 0; i < total; i++) {
      /* checked between pieces, so a cancel stops at a chunk boundary and never mid-piece */
      if (isCancelled?.call() ?? false) throw const UploadCancelled();
      final bytes = await raf.read(chunkSize);
      final tmp = File('${dir.path}/$guid.part$i');
      await tmp.writeAsBytes(bytes);
      final last = i == total - 1;
      Map up = const {};
      Object? failure;
      try {
        for (var attempt = 1; attempt <= attempts; attempt++) {
          try {
            up = await send(<String, String>{
              'type': type,
              'handle': 'publisher-$type', /* not an ads handle: the site checks the normal upload permission */
              'multiple': 'false',
              'name': name,
              'guid': guid,
              'chunkIndex': '$i',
              'totalChunks': '$total',
            }, tmp.path).timeout(pieceTimeout);
            final code = up['statusCode'];
            /* the handler's refusal is a 200 with a callback body: it is an answer, so it is not
               retried, and its own words go to the upload row */
            final callbackSaid = siteCallbackRefusal(up);
            if (callbackSaid.isNotEmpty) {
              failure = UploadRejected(callbackSaid, raw: rawAnswer(up));
              break;
            }
            final source = _sourceOf(up);
            /* the file only exists once the last piece has been answered with a source: a 200
               that carries no source means the site's own finishing step died, which is worth
               sending that last piece again */
            if (code == 200 && (!last || source.isNotEmpty)) {
              failure = null;
              break;
            }
            final said = _said(up);
            if (code == 200) {
              failure = UploadRejected(
                  said.isEmpty ? 'the site did not finish the file' : said,
                  raw: rawAnswer(up));
            } else {
              failure = UploadRejected(said.isEmpty ? 'HTTP $code' : said,
                  raw: rawAnswer(up));
              /* answered, not dropped: the site refused this piece in words, so a retry repeats it */
              if (code is int && code >= 400 && code < 500) break;
            }
          } catch (e) {
            if (e is UploadCancelled) rethrow;
            failure = e;
          }
          if (attempt < attempts) {
            onPieceRetry?.call(i, attempt, failure);
            await Future<void>.delayed(retryDelay * (attempt * attempt));
          }
        }
        /* a refusal in the site's callback body is final even when the status is 200 and this is
           not the last piece: without this a refused middle piece finished the file as if it had
           been stored */
        if (failure is UploadRejected ||
            up['statusCode'] != 200 ||
            (last && _sourceOf(up).isEmpty)) {
          throw describeUploadError(failure);
        }
        onProgress?.call(i + 1, total);
        if (last) return _sourceOf(up);
      } finally {
        if (await tmp.exists()) await tmp.delete();
      }
    }
  } finally {
    await raf.close();
  }
  throw 'upload failed';
}
