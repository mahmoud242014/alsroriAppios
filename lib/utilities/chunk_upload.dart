import 'dart:io';

import 'functions.dart' show getGUID;

typedef ChunkSender = Future<Map> Function(Map<String, String> body, String chunkPath);

/// Thrown when a file is cancelled while it is still sending. A cancellation is not a failure: the
/// screen says the file was cancelled and offers to send it again, without calling the site broken.
class UploadCancelled implements Exception {
  const UploadCancelled();
  @override
  String toString() => 'upload cancelled';
}

/// Uploads [file] through the site's data/upload handler in [chunkSize] pieces.
/// Only the last chunk's response carries the stored source, which is returned.
/// [send] performs one request (injected so the loop can be tested without a network).
Future<String> uploadChunked({
  required File file,
  required String type,
  required ChunkSender send,
  int chunkSize = 2 * 1024 * 1024,
  String Function()? guidFn,
  Directory? tempDir,
  void Function(int done, int total)? onProgress,
  bool Function()? isCancelled,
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
      Map up;
      try {
        up = await send(<String, String>{
          'type': type,
          'handle': 'publisher-$type', /* not an ads handle: the site checks the normal upload permission */
          'multiple': 'false',
          'name': name,
          'guid': guid,
          'chunkIndex': '$i',
          'totalChunks': '$total',
        }, tmp.path);
      } finally {
        if (await tmp.exists()) await tmp.delete();
      }
      if (up['statusCode'] != 200) {
        throw (up['body']?['message']?.toString() ?? 'upload failed');
      }
      onProgress?.call(i + 1, total);
      if (i == total - 1) {
        final d = up['body']?['data'];
        if (d == null || d.toString().isEmpty) throw 'upload failed';
        return d.toString();
      }
    }
  } finally {
    await raf.close();
  }
  throw 'upload failed';
}
