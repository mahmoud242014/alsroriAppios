import 'dart:convert';

/// One file a background upload has to send: its local path, the site's upload type, and the name
/// the person recognises.
class UploadJobFile {
  const UploadJobFile({
    required this.path,
    required this.kind,
    required this.name,
  });

  final String path;

  /// photos | video | reel | audio
  final String kind;
  final String name;

  bool get isPhoto => kind == 'photos';

  Map<String, dynamic> toJson() =>
      <String, dynamic>{'path': path, 'kind': kind, 'name': name};

  static UploadJobFile fromJson(Map raw) => UploadJobFile(
        path: (raw['path'] ?? '').toString(),
        kind: (raw['kind'] ?? 'photos').toString(),
        name: (raw['name'] ?? '').toString(),
      );
}

/// A whole upload handed to the background service: what to send, who is sending it, and what to
/// publish once the files are on the site.
///
/// It is written to a file before the service starts, because the service may run in another
/// isolate and can be started again by the system after the app was killed: the file is the only
/// thing that survives both.
class UploadJob {
  const UploadJob({
    required this.files,
    required this.publish,
    required this.token,
    required this.lang,
    this.headers = const {},
    this.videoKind = 'video',
  });

  final List<UploadJobFile> files;

  /// The exact body the publish call needs, minus the fields the uploads fill in.
  final Map<String, dynamic> publish;
  final String token;
  final String lang;

  /// The exact request headers the app uses (api key, auth token, language). Captured in the app
  /// and carried in the job, because the background isolate cannot rebuild them: device info and
  /// prefs are plugin calls it does not own.
  final Map<String, String> headers;
  final String videoKind;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'files': [for (final f in files) f.toJson()],
        'publish': publish,
        'token': token,
        'lang': lang,
        'headers': headers,
        'videoKind': videoKind,
      };

  static UploadJob fromJson(Map raw) => UploadJob(
        files: [
          for (final f in (raw['files'] as List? ?? const []))
            if (f is Map) UploadJobFile.fromJson(f),
        ],
        publish: Map<String, dynamic>.from(
            (raw['publish'] as Map?) ?? const <String, dynamic>{}),
        token: (raw['token'] ?? '').toString(),
        lang: (raw['lang'] ?? '').toString(),
        headers: {
          for (final e in ((raw['headers'] as Map?) ?? const {}).entries)
            e.key.toString(): e.value.toString(),
        },
        videoKind: (raw['videoKind'] ?? 'video').toString(),
      );

  String encode() => jsonEncode(toJson());

  static UploadJob? decode(String raw) {
    try {
      final d = jsonDecode(raw);
      return d is Map ? UploadJob.fromJson(d) : null;
    } catch (_) {
      return null;
    }
  }
}

/// What the job came to. Written back to the same file so the app can tell the person what
/// happened while it was away.
class UploadJobResult {
  const UploadJobResult({
    required this.ok,
    this.message = '',
    this.published = false,
    this.uploaded = 0,
  });

  final bool ok;
  final String message;

  /// True when the post itself was accepted by the site, not just the files.
  final bool published;
  final int uploaded;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'ok': ok,
        'message': message,
        'published': published,
        'uploaded': uploaded,
      };

  static UploadJobResult fromJson(Map raw) => UploadJobResult(
        ok: raw['ok'] == true,
        message: (raw['message'] ?? '').toString(),
        published: raw['published'] == true,
        uploaded: (raw['uploaded'] as num?)?.toInt() ?? 0,
      );
}
