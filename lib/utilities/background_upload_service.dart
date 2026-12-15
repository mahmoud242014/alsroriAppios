import 'dart:async';
import 'dart:ui' show DartPluginRegistrant;
import 'dart:convert';
import 'dart:io';

import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../common/config.dart';
import 'upload_job.dart';
import 'upload_worker.dart';
import 'direct_upload.dart' show uploadDirect;

/// Android runs the upload in a foreground service, which is the only thing that keeps it going
/// when the screen is off, another app is in front, or the app has been swiped away.
///
/// The job is written to a file first, so a service that the system restarts hours later still
/// knows what to do, and the outcome is written back to a file the app reads when it comes back.
/// Whether this build hands a running upload to an Android foreground service when the person
/// leaves the app. Google Play asks for a recorded demo of every foreground service an app
/// declares, and this one will not be recorded, so the Play build ships without a foreground
/// service at all: it passes --dart-define=BACKGROUND_UPLOAD=false, the hand-off never happens and
/// no service is ever started. The manifest removes the service and its permissions to match.
///
/// The default is true, so any build without the define keeps the behaviour it had.
const bool kBackgroundUploadEnabled =
    bool.fromEnvironment('BACKGROUND_UPLOAD', defaultValue: true);

const String kUploadChannelId = 'alsrori_uploads';
const int kUploadNotificationId = 8911;

Future<Directory> _dir() async {
  final base = await getApplicationSupportDirectory();
  return base;
}

Future<File> uploadJobFile() async => File('${(await _dir()).path}/upload_job.json');
Future<File> uploadResultFile() async =>
    File('${(await _dir()).path}/upload_job_result.json');

/// Registers the service handler. Called once from main(); it does not start anything by itself.
Future<void> initBackgroundUploads() async {
  final service = FlutterBackgroundService();
  await service.configure(
    androidConfiguration: AndroidConfiguration(
      onStart: uploadServiceEntry,
      autoStart: false,
      autoStartOnBoot: false,
      isForegroundMode: true,
      notificationChannelId: kUploadChannelId,
      initialNotificationTitle: 'Alsrori',
      initialNotificationContent: 'Preparing your upload',
      foregroundServiceNotificationId: kUploadNotificationId,
      foregroundServiceTypes: const [AndroidForegroundType.dataSync],
    ),
    iosConfiguration: IosConfiguration(autoStart: false),
  );
}

/// Hands a job to the service. Returns false when the job could not be stored, which the caller
/// must treat as "the upload did not start" rather than as a silent success.
Future<bool> startBackgroundUpload(UploadJob job) async {
  try {
    final file = await uploadJobFile();
    await file.parent.create(recursive: true);
    await file.writeAsString(job.encode(), flush: true);
    final result = await uploadResultFile();
    if (await result.exists()) await result.delete();
    final started = await FlutterBackgroundService().startService();
    return started;
  } catch (_) {
    return false;
  }
}

/// The outcome of the last background job, if it finished while the app was away. Reading it
/// clears it, so the same result is never shown twice.
Future<UploadJobResult?> takeBackgroundUploadResult() async {
  try {
    final file = await uploadResultFile();
    if (!await file.exists()) return null;
    final raw = await file.readAsString();
    await file.delete();
    final decoded = jsonDecode(raw);
    return decoded is Map ? UploadJobResult.fromJson(decoded) : null;
  } catch (_) {
    return null;
  }
}

/// The service itself. Runs in its own isolate: no widgets, no plugins beyond what it needs.
@pragma('vm:entry-point')
void uploadServiceEntry(ServiceInstance service) async {
  DartPluginRegistrant.ensureInitialized();
  final android = service is AndroidServiceInstance ? service : null;
  service.on('stopService').listen((_) => service.stopSelf());

  Future<void> say(String text) async {
    try {
      android?.setForegroundNotificationInfo(
        title: 'Alsrori',
        content: text,
      );
    } catch (_) {/* a notification that cannot update must not stop the upload */}
  }

  try {
    final file = await uploadJobFile();
    if (!await file.exists()) {
      service.stopSelf();
      return;
    }
    final job = UploadJob.decode(await file.readAsString());
    if (job == null || job.files.isEmpty) {
      service.stopSelf();
      return;
    }
    await say('Starting ${job.files.length} file(s)');
    final client = http.Client();
    final result = await runUploadJob(
      job,
      /* the composer sends video straight to storage; the background has to do the same, or a
         reel handed off when the app is backgrounded goes up the slow host route and fails at a
         size the website itself never uses */
      direct: (file, onProgress, {onNote}) => uploadDirect(
        file: File(file.path),
        kind: file.kind,
        name: file.name,
        onProgress: onProgress,
        onNote: onNote,
      ),
      onProgress: (index, sent, total) {
        final pct = total <= 0 ? 0 : (sent * 100 / total).round();
        final which = index + 1;
        unawaited(say('Uploading $which/${job.files.length} - $pct%'));
        try {
          /* the app's own bar follows this, so it is honest while the work happens out here */
          service.invoke('uploadProgress', {
            'index': index,
            'sent': sent,
            'total': total,
            'files': job.files.length,
          });
        } catch (_) {/* a lost event only costs a frame of the bar */}
      },
      send: (endpoint, {fields, filePath, onProgress}) =>
          _send(client, job, endpoint,
              fields: fields, filePath: filePath, onProgress: onProgress),
    );
    client.close();
    await uploadResultFile().then((f) => f.writeAsString(jsonEncode(result.toJson()), flush: true));
    await say(result.published ? 'Posted' : 'Upload finished');
    try {
      service.invoke('uploadDone', {
        'ok': result.ok,
        'files': job.files.length,
        'message': result.message,
      });
    } catch (_) {}
  } catch (e) {
    final failed = UploadJobResult(ok: false, message: e is String ? e : 'upload failed');
    try {
      await uploadResultFile()
          .then((f) => f.writeAsString(jsonEncode(failed.toJson()), flush: true));
    } catch (_) {}
  } finally {
    try {
      final done = await uploadJobFile();
      if (await done.exists()) await done.delete();
    } catch (_) {/* a leftover job file is retried, never a reason to crash the service */}
    service.stopSelf();
  }
}

/// One request to the site from inside the service: the same route, the same fields, the same
/// headers the app sends, so the site cannot tell the two apart.
Future<Map<String, dynamic>> _send(
  http.Client client,
  UploadJob job,
  String endpoint, {
  Map<String, String>? fields,
  String? filePath,
  void Function(int sent, int total)? onProgress,
}) async {
  final uri = Uri.parse('$apiBaseURL/$endpoint');
  if (filePath == null) {
    /* reads and writes that carry a JSON body: the publish call */
    final res = await client.post(
      uri,
      headers: {...job.headers, 'Content-Type': 'application/json'},
      body: jsonEncode(fields ?? const {}),
    );
    final decoded = _decode(res.body);
    return {
      'statusCode': res.statusCode,
      'message': decoded['message'],
      'data': decoded['data'],
    };
  }
  final request = http.MultipartRequest('POST', uri);
  request.headers.addAll(job.headers);
  request.fields.addAll(fields ?? const {});
  request.files.add(await http.MultipartFile.fromPath('file', filePath));
  final streamed = await client.send(request);
  final body = await http.Response.fromStream(streamed);
  onProgress?.call(request.contentLength, request.contentLength);
  final decoded = _decode(body.body);
  return {
    'statusCode': body.statusCode,
    'message': decoded['message'],
    'data': decoded['data'],
  };
}

Map<String, dynamic> _decode(String raw) {
  try {
    final d = raw.isEmpty ? null : jsonDecode(raw);
    return d is Map ? Map<String, dynamic>.from(d) : <String, dynamic>{};
  } catch (_) {
    return <String, dynamic>{};
  }
}
