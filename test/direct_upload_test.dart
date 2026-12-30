import 'dart:io';

import 'package:alsrori_app/utilities/direct_upload.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

/// Answers a PUT without a network and hands the request to the test.
class _CapturingClient extends http.BaseClient {
  _CapturingClient(this.onRequest);
  final void Function(http.BaseRequest request) onRequest;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    onRequest(request);
    await request.finalize().drain<void>();
    return http.StreamedResponse(const Stream<List<int>>.empty(), 200);
  }
}

void main() {
  late Directory dir;
  late File file;
  setUp(() async {
    /* what one test's refusal taught the session must not follow the next test */
    resetDirectRefusals();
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
      put: (url, f, mime, {onProgress, timeout = const Duration(minutes: 10), disposition}) async {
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
      put: (u, f, m, {onProgress, timeout = const Duration(minutes: 10), disposition}) async =>
          fail('nothing may be put when the mint is refused'),
    );
    expect(src, isNull);
    expect(notes.last, contains('Reels are not allowed'));
  });

  test('a 403 from storage falls back and never throws', () async {
    final notes = <String>[];
    final src = await uploadDirect(
      file: file,
      kind: 'video',
      onNote: notes.add,
      call: (endpoint, body) async => endpoint.endsWith('mint') ? ok(minted) : ok({'src': 'x'}),
      put: (u, f, m, {onProgress, timeout = const Duration(minutes: 10), disposition}) async {
        throw const SocketException('Connection reset by peer');
      },
    );
    expect(src, isNull);
    expect(notes.last, contains('connection dropped'));
  });

  test('a refused confirm falls back; a file over the route cap never leaves the phone', () async {
    final refused = await uploadDirect(
      file: file,
      kind: 'reel',
      call: (endpoint, body) async =>
          endpoint.endsWith('mint') ? ok(minted) : no(400, 'sha256 does not match'),
      put: (u, f, m, {onProgress, timeout = const Duration(minutes: 10), disposition}) async {},
    );
    expect(refused, isNull);

    var put = false;
    /* the site's own ceiling is thrown, not swallowed: the person is told the number and asked for
       a smaller file instead of the whole thing going the slow way to fail at the end */
    await expectLater(
      uploadDirect(
        file: file,
        kind: 'reel',
        call: (endpoint, body) async => ok({...minted, 'max_size': 10}),
        put: (u, f, m, {onProgress, timeout = const Duration(minutes: 10), disposition}) async => put = true,
      ),
      throwsA(isA<UploadTooLarge>()),
    );
    expect(put, isFalse, reason: 'a file over the cap never leaves the phone');
  });

  test('a mint that answers without a url or mime is not used', () async {
    var put = false;
    final src = await uploadDirect(
      file: file,
      kind: 'reel',
      call: (endpoint, body) async => ok({'key': 'k', 'url': '', 'mime': ''}),
      put: (u, f, m, {onProgress, timeout = const Duration(minutes: 10), disposition}) async => put = true,
    );
    expect(src, isNull);
    expect(put, isFalse);
  });

  test('a permanent mint refusal is remembered, so the next file does not pay it again', () async {
    resetDirectRefusals();
    var mints = 0;
    final notes = <String>[];
    Future<String?> once() => uploadDirect(
          file: file,
          kind: 'reel',
          onNote: notes.add,
          call: (endpoint, body) async {
            if (endpoint.endsWith('mint')) {
              mints++;
              return no(400, 'The file type is not valid or not supported');
            }
            return ok({'src': 'x'});
          },
          put: (url, f, mime, {onProgress, timeout = const Duration(minutes: 10), disposition}) async {},
        );

    expect(await once(), isNull);
    expect(await once(), isNull);
    expect(mints, 1, reason: 'the second file must not ask a mint that will not change');
    expect(notes.any((n) => n.contains('refused earlier this session')), isTrue);
    resetDirectRefusals();
  });

  test('a refusal that could pass on a retry is never remembered', () async {
    resetDirectRefusals();
    var mints = 0;
    Future<String?> once() => uploadDirect(
          file: file,
          kind: 'reel',
          call: (endpoint, body) async {
            if (endpoint.endsWith('mint')) {
              mints++;
              return no(429, 'Too many requests');
            }
            return ok({'src': 'x'});
          },
          put: (url, f, mime, {onProgress, timeout = const Duration(minutes: 10), disposition}) async {},
        );

    await once();
    await once();
    expect(mints, 2, reason: 'a rate limit is worth asking again');
    expect(permanentMintRefusal(429), isFalse);
    expect(permanentMintRefusal(401), isFalse);
    expect(permanentMintRefusal(400), isTrue);
    expect(permanentMintRefusal(500), isFalse);
  });

  test('the PUT carries the mint mime as Content-Type and nothing the site did not sign', () async {
    Map<String, String> headers = const {};
    var length = -1;
    await putWholeFile(
      'https://storage.example/signed?sig=abc',
      file,
      'video/mp4',
      clientFactory: () => _CapturingClient((request) {
        headers = Map<String, String>.from(request.headers);
        length = request.contentLength ?? -1;
      }),
    );
    expect(headers['Content-Type'], 'video/mp4',
        reason: 'confirm reads the stored type back and refuses an object with none');
    expect(headers.containsKey('Content-Disposition'), isFalse,
        reason: 'the site stopped signing it, and an unsigned header is a 403');
    expect(length, file.lengthSync());
  });

  test('the name the site tests the type against keeps the file extension', () {
    expect(directName(File('/tmp/image_picker_ABC.MOV'), 'reel'), endsWith('.mov'));
    expect(directName(File('/tmp/image_picker_ABC'), 'reel'), endsWith('.mp4'));
    expect(directName(File('/tmp/a.b/c'), 'video'), endsWith('.mp4'));
  });

  test('a dropped connection retries the PUT once and still uploads', () async {
    resetDirectRefusals();
    final file = File('${Directory.systemTemp.path}/reel_15mb.mp4')
      ..writeAsBytesSync(List<int>.filled(2048, 7));
    var puts = 0;
    final notes = <String>[];
    final src = await uploadDirect(
      file: file,
      kind: 'video',
      call: (endpoint, body) async {
        if (endpoint.endsWith('/mint')) {
          return {
            'statusCode': 200,
            'body': {
              'data': {
                'key': 'videos/a.mp4',
                'url': 'https://r2.example/put',
                'mime': 'video/mp4',
                'max_size': 157286400,
              }
            }
          };
        }
        return {'statusCode': 200, 'body': {'data': {'src': 'videos/2026/12/a.mp4'}}};
      },
      put: (url, f, mime, {onProgress, timeout = const Duration(minutes: 10), disposition}) async {
        puts++;
        if (puts == 1) throw const SocketException('connection dropped');
      },
      onNote: notes.add,
    );
    expect(puts, 2, reason: 'one retry, then the upload goes through');
    expect(src, 'videos/2026/12/a.mp4');
    expect(notes.any((n) => n.startsWith('put:') && n.contains('retrying once')), isTrue);
  });

  test('a refused extension does not poison the whole kind for the session', () async {
    resetDirectRefusals();
    final mov = File('${Directory.systemTemp.path}/reel.mov')..writeAsBytesSync(const [1, 2, 3]);
    final mp4 = File('${Directory.systemTemp.path}/reel.mp4')..writeAsBytesSync(const [4, 5, 6]);
    final asked = <String>[];
    Future<Map<String, dynamic>> call(String endpoint, Map<String, String> body) async {
      if (endpoint.endsWith('/mint')) {
        asked.add(body['name']!);
        if ((body['name'] ?? '').endsWith('.mov')) {
          return {'statusCode': 400, 'body': {'message': 'The file type is not valid or not supported'}};
        }
        return {
          'statusCode': 200,
          'body': {
            'data': {'key': 'videos/b.mp4', 'url': 'https://r2.example/put', 'mime': 'video/mp4'}
          }
        };
      }
      return {'statusCode': 200, 'body': {'data': {'src': 'videos/2026/12/b.mp4'}}};
    }

    Future<void> put(String url, File f, String mime,
        {void Function(int, int)? onProgress, Duration timeout = const Duration(minutes: 10), String? disposition}) async {}

    expect(await uploadDirect(file: mov, kind: 'video', call: call, put: put), isNull);
    /* the .mov was refused and remembered for that extension only; a .mp4 still goes direct */
    expect(await uploadDirect(file: mp4, kind: 'video', call: call, put: put), 'videos/2026/12/b.mp4');
    expect(asked.where((n) => n.endsWith('.mp4')).length, 1);
  });
}
