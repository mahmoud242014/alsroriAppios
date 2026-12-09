import 'dart:io';

import 'package:alsrori_app/utilities/direct_upload.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory dir;
  late File file;
  setUp(() async {
    dir = Directory.systemTemp.createTempSync('direct');
    file = File('${dir.path}/reel.MOV')
      ..writeAsBytesSync(List<int>.generate(2048, (i) => i % 251));
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Map<String, dynamic> ok(dynamic data) => {'statusCode': 200, 'body': {'data': data}};
  Map<String, dynamic> no(int code, String message) =>
      {'statusCode': code, 'body': {'status': 'error', 'message': message}};

  final minted = {
    'key': 'uploads/2026/12/reel.mp4',
    'url': 'https://storage.example/signed?sig=abc',
    'mime': 'video/mp4',
    'max_size': 104857600,
    'expires_in': 600,
  };

  test('mint, one whole-file PUT, confirm: the stored source comes back', () async {
    final calls = <String>[];
    var putUrl = '';
    var putMime = '';
    var putBytes = 0;
    var sent = 0;
    final src = await uploadDirect(
      file: file,
      kind: 'reel',
      call: (endpoint, body) async {
        calls.add('$endpoint ${body['kind']} ${body['size']} ${body['sha256']!.substring(0, 8)}');
        return endpoint.endsWith('mint') ? ok(minted) : ok({'src': 'uploads/2026/12/reel.mp4', 'size': 2048});
      },
      put: (url, f, mime, {onProgress, timeout = const Duration(minutes: 10)}) async {
        putUrl = url;
        putMime = mime;
        putBytes = f.lengthSync();
        onProgress?.call(1024, 2048);
        sent = 1024;
      },
      onProgress: (s, t) => sent = s,
    );
    expect(src, 'uploads/2026/12/reel.mp4');
    expect(putUrl, minted['url']);
    expect(putMime, 'video/mp4');
    expect(putBytes, 2048);
    expect(sent, 1024);
    expect(calls.length, 2);
    expect(calls.first, startsWith('data/upload/direct/mint reel 2048 '));
    expect(calls.last, startsWith('data/upload/direct/confirm '));
  });

  test('a refused mint falls back silently and says why in the log only', () async {
    final notes = <String>[];
    final src = await uploadDirect(
      file: file,
      kind: 'reel',
      onNote: notes.add,
      call: (endpoint, body) async => no(403, 'Reels are not allowed for this account'),
      put: (u, f, m, {onProgress, timeout = const Duration(minutes: 10)}) async =>
          fail('nothing may be put when the mint is refused'),
    );
    expect(src, isNull);
    expect(notes.single, contains('Reels are not allowed'));
  });

  test('a 403 from storage falls back and never throws', () async {
    final notes = <String>[];
    final src = await uploadDirect(
      file: file,
      kind: 'video',
      onNote: notes.add,
      call: (endpoint, body) async => endpoint.endsWith('mint') ? ok(minted) : ok({'src': 'x'}),
      put: (u, f, m, {onProgress, timeout = const Duration(minutes: 10)}) async {
        throw const SocketException('Connection reset by peer');
      },
    );
    expect(src, isNull);
    expect(notes.single, contains('connection dropped'));
  });

  test('a refused confirm falls back; a file over the route cap never leaves the phone', () async {
    final refused = await uploadDirect(
      file: file,
      kind: 'reel',
      call: (endpoint, body) async =>
          endpoint.endsWith('mint') ? ok(minted) : no(400, 'sha256 does not match'),
      put: (u, f, m, {onProgress, timeout = const Duration(minutes: 10)}) async {},
    );
    expect(refused, isNull);

    var put = false;
    final notes = <String>[];
    final tooBig = await uploadDirect(
      file: file,
      kind: 'reel',
      onNote: notes.add,
      call: (endpoint, body) async => ok({...minted, 'max_size': 10}),
      put: (u, f, m, {onProgress, timeout = const Duration(minutes: 10)}) async => put = true,
    );
    expect(tooBig, isNull);
    expect(put, isFalse);
    expect(notes.single, contains('over the 10'));
  });

  test('a mint that answers without a url or mime is not used', () async {
    var put = false;
    final src = await uploadDirect(
      file: file,
      kind: 'reel',
      call: (endpoint, body) async => ok({'key': 'k', 'url': '', 'mime': ''}),
      put: (u, f, m, {onProgress, timeout = const Duration(minutes: 10)}) async => put = true,
    );
    expect(src, isNull);
    expect(put, isFalse);
  });

  test('the name the site tests the type against keeps the file extension', () {
    expect(directName(File('/tmp/image_picker_ABC.MOV'), 'reel'), endsWith('.mov'));
    expect(directName(File('/tmp/image_picker_ABC'), 'reel'), endsWith('.mp4'));
    expect(directName(File('/tmp/a.b/c'), 'video'), endsWith('.mp4'));
  });
}
