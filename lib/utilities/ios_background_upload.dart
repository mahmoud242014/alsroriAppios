import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../common/config.dart';
import 'upload_job.dart';

/// iOS cannot run our code while the app is suspended, so the upload is handed to the system's own
/// background URLSession (see AppDelegate.swift) and the answer is collected when the app is awake
/// again. The publish call is the one step that waits for that: it cannot run asleep.
const MethodChannel kIosUploadChannel = MethodChannel('alsrori/background_upload');

Future<File> _jobFile() async {
  final dir = await getApplicationDocumentsDirectory();
  return File('${dir.path}/alsrori_ios_upload_job.json');
}

/// Hands every file to the system. Returns false when the app could not even queue them, which the
/// caller must treat as "not started", never as success.
Future<bool> startIosBackgroundUpload(UploadJob job) async {
  if (!Platform.isIOS || job.files.isEmpty) return false;
  try {
    await (await _jobFile()).writeAsString(job.encode(), flush: true);
    for (var i = 0; i < job.files.length; i++) {
      final file = job.files[i];
      final queued = await kIosUploadChannel.invokeMethod<bool>('enqueue', {
        'id': '$i|${file.kind}|${file.name}',
        'url': '$apiBaseURL/data/upload',
        'filePath': file.path,
        'name': file.name,
        'fields': <String, String>{
          'type': file.kind,
          'handle': file.isPhoto ? 'x-image' : 'publisher-${file.kind}',
          'multiple': 'false',
          'name': file.name,
          'guid': 'bg${DateTime.now().microsecondsSinceEpoch}_$i',
        },
        'headers': job.headers,
      });
      if (queued != true) return false;
    }
    return true;
  } catch (_) {
    return false;
  }
}

/// What the background uploads came to, once every file has finished. Null while anything is still
/// going, and null when there was no background job at all. When every file landed, the post is
/// published here, now that the app is awake.
Future<UploadJobResult?> takeIosUploadOutcome() async {
  if (!Platform.isIOS) return null;
  try {
    final jobFile = await _jobFile();
    if (!await jobFile.exists()) return null;
    final job = UploadJob.decode(await jobFile.readAsString());
    if (job == null || job.files.isEmpty) return null;
    final raw = await kIosUploadChannel.invokeListMethod<dynamic>('results');
    final rows = [
      for (final r in (raw ?? const []))
        if (r is Map) Map<String, dynamic>.from(r),
    ];
    if (rows.isEmpty) return null;
    if (rows.any((r) => (r['status'] ?? '') == 'uploading')) return null;

    final done = <int, String>{};
    final failed = <String>[];
    for (final row in rows) {
      final id = (row['id'] ?? '').toString();
      final index = int.tryParse(id.split('|').first);
      if ((row['status'] ?? '') == 'done' && index != null && row['data'] != null) {
        done[index] = row['data'].toString();
      } else {
        final said = (row['message'] ?? '').toString().trim();
        if (said.isNotEmpty) failed.add(said);
      }
    }
    await _clear(rows);
    await jobFile.delete();

    if (failed.isNotEmpty || done.length != job.files.length) {
      return UploadJobResult(
        ok: false,
        message: failed.isNotEmpty ? failed.first : 'upload failed',
        uploaded: done.length,
      );
    }
    final photos = <String>[];
    String? videoSource;
    for (var i = 0; i < job.files.length; i++) {
      final src = done[i];
      if (src == null) continue;
      if (job.files[i].isPhoto) {
        photos.add(src);
      } else {
        videoSource = src;
      }
    }
    final body = <String, dynamic>{
      ...job.publish,
      if (photos.isNotEmpty) 'photos': photos,
      if (videoSource != null) job.videoKind: videoSource,
    };
    final res = await http.post(
      Uri.parse('$apiBaseURL/feed/post/publish'),
      headers: {...job.headers, 'Content-Type': 'application/json'},
      body: jsonEncode(body),
    );
    final decoded = _decode(res.body);
    if (res.statusCode != 200) {
      final said = (decoded['message'] ?? '').toString().trim();
      return UploadJobResult(
        ok: false,
        message: said.isEmpty ? 'the post did not go through' : said,
        uploaded: done.length,
      );
    }
    return UploadJobResult(
      ok: true,
      published: true,
      uploaded: done.length,
    );
  } catch (_) {
    return null;
  }
}

Future<void> _clear(List<Map<String, dynamic>> rows) async {
  for (final row in rows) {
    try {
      await kIosUploadChannel.invokeMethod<bool>('clear', {'id': (row['id'] ?? '').toString()});
    } catch (_) {/* a record that will not clear is retried, never a reason to fail the post */}
  }
}

Map<String, dynamic> _decode(String raw) {
  try {
    final d = raw.isEmpty ? null : jsonDecode(raw);
    return d is Map ? Map<String, dynamic>.from(d) : <String, dynamic>{};
  } catch (_) {
    return <String, dynamic>{};
  }
}
