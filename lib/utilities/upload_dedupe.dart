import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import 'functions.dart' show sendAPIRequest;

/// The site keeps every uploaded file keyed by its sha256, so a file it already holds does not have
/// to be sent again. POST data/upload/check {sha256, size, kind} answers found:true with the stored
/// src (and a thumbnail when the site made one), or found:false. Anything else - a 400, an auth
/// failure, a malformed body, a hash that cannot be computed - means "upload it normally": the
/// check is an optimisation and must never block a publish.
typedef UploadCheckSender = Future<Map<String, dynamic>> Function(Map<String, dynamic> body);

Future<Map<String, dynamic>> Function(Map<String, dynamic> body) uploadCheckSender = (body) =>
    sendAPIRequest('data/upload/check', method: 'POST', body: body);

/// sha256 of a file, read in chunks so a large video never has to fit in memory.
Future<String> sha256OfFile(File file) async => (await sha256.bind(file.openRead()).first).toString();

class FileIdentity {
  final String sha256;
  final int size;
  const FileIdentity(this.sha256, this.size);
}

/// The hash and size the check sends. Replaceable in tests: a widget test cannot do real file I/O
/// inside its fake clock, and the streaming hash itself is covered by its own unit test.
Future<FileIdentity> Function(File file) fileIdentity =
    (file) async => FileIdentity(await sha256OfFile(file), await file.length());

class UploadCheckResult {
  final bool found;
  final String src;
  final String thumbnail;
  final String name;
  final String type;
  final int size;

  const UploadCheckResult({
    required this.found,
    this.src = '',
    this.thumbnail = '',
    this.name = '',
    this.type = '',
    this.size = 0,
  });

  static const none = UploadCheckResult(found: false);

  static UploadCheckResult? parse(dynamic body) {
    if (body is! Map) return null;
    final data = body['data'];
    if (data is! Map) return null;
    if (data['found'] != true) return const UploadCheckResult(found: false);
    final src = (data['src'] ?? '').toString();
    if (src.isEmpty) return null; /* a hit without a source is unusable: upload instead */
    return UploadCheckResult(
      found: true,
      src: src,
      thumbnail: (data['thumbnail'] ?? '').toString(),
      name: (data['name'] ?? '').toString(),
      type: (data['type'] ?? '').toString(),
      size: int.tryParse('${data['size'] ?? 0}') ?? 0,
    );
  }
}

/// Asks the site whether it already holds [file]. Null means "no usable answer": the caller uploads.
Future<UploadCheckResult?> checkUploaded(File file, String kind) async {
  try {
    final id = await fileIdentity(file);
    if (id.size <= 0) return null;
    final r = await uploadCheckSender({'sha256': id.sha256, 'size': id.size, 'kind': kind});
    if (r['statusCode'] != 200) return null;
    final body = r['body'];
    if (body is String) return UploadCheckResult.parse(jsonDecode(body));
    return UploadCheckResult.parse(body);
  } catch (_) {
    return null;
  }
}
