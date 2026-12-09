import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:alsrori_app/utilities/chunk_upload.dart';
import 'package:alsrori_app/utilities/functions.dart' show nonJsonAnswer;
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('chunk'));
  tearDown(() => dir.deleteSync(recursive: true));

  Future<File> make(int n) async {
    final r = Random(7);
    final f = File('${dir.path}/clip.MP4');
    await f.writeAsBytes(Uint8List.fromList(List.generate(n, (_) => r.nextInt(256))));
    return f;
  }

  test('reassembles identical bytes, in order, with consistent fields; temp chunks removed', () async {
    final f = await make(5 * 1024 + 123);
    final got = <int, List<int>>{};
    final bodies = <Map<String, String>>[];
    final src = await uploadChunked(
      file: f, type: 'reel', chunkSize: 2048, guidFn: () => 'g1', tempDir: dir,
      send: (b, p) async {
        bodies.add(b);
        got[int.parse(b['chunkIndex']!)] = await File(p).readAsBytes();
        final last = int.parse(b['chunkIndex']!) == int.parse(b['totalChunks']!) - 1;
        return {'statusCode': 200, 'body': last ? {'data': 'videos/2026/11/x.mp4'} : {'status': 'ok'}};
      },
    );
    expect(src, 'videos/2026/11/x.mp4');
    expect(bodies.length, 3);
    expect(bodies.map((b) => b['totalChunks']).toSet(), {'3'});
    expect(bodies.map((b) => b['guid']).toSet(), {'g1'});
    expect(bodies.map((b) => b['name']).toSet().length, 1);
    expect(bodies.first['name']!.endsWith('.mp4'), true);
    expect(bodies.first['handle'], 'publisher-reel');
    expect(bodies.first['type'], 'reel');
    final all = [for (var i = 0; i < 3; i++) ...got[i]!];
    expect(all, await f.readAsBytes());
    expect(dir.listSync().where((e) => e.path.contains('.part')).isEmpty, true);
  });

  test('exact multiple of chunk size has no empty trailing chunk', () async {
    final f = await make(4096);
    var n = 0;
    await uploadChunked(file: f, type: 'video', chunkSize: 2048, tempDir: dir, send: (b, p) async {
      n++;
      return {'statusCode': 200, 'body': {'data': 'videos/2026/11/y.mp4'}};
    });
    expect(n, 2);
  });

  test('server error on a middle chunk stops the loop and cleans up', () async {
    final f = await make(6000);
    var n = 0;
    await expectLater(
      uploadChunked(file: f, type: 'video', chunkSize: 2048, tempDir: dir, send: (b, p) async {
        n++;
        return n == 2 ? {'statusCode': 400, 'body': {'message': 'The file type is not valid or not supported'}} : {'statusCode': 200, 'body': {}};
      }),
      throwsA('The file type is not valid or not supported'),
    );
    expect(n, 2);
    expect(dir.listSync().where((e) => e.path.contains('.part')).isEmpty, true);
  });

  test('a dropped connection on one piece is retried and the file still completes', () async {
    final f = await make(6000);
    var n = 0;
    final retried = <int>[];
    final src = await uploadChunked(
      file: f, type: 'reel', chunkSize: 2048, guidFn: () => 'g2', tempDir: dir,
      retryDelay: Duration.zero,
      onPieceRetry: (piece, attempt, error) => retried.add(piece),
      send: (b, p) async {
        n++;
        if (n == 2) throw const SocketException('Connection reset by peer');
        return {'statusCode': 200, 'body': {'data': 'videos/2026/11/z.mp4'}};
      },
    );
    expect(src, 'videos/2026/11/z.mp4');
    expect(retried, [1]); /* the second piece dropped, the first went through */
    expect(n, 4); /* piece 0, piece 0 again, piece 1, piece 2 */
    expect(dir.listSync().where((e) => e.path.contains('.part')).isEmpty, true);
  });

  test('a host error page is retried and reported in words, never as a bare failure', () async {
    final f = await make(2048);
    var n = 0;
    Object? last;
    await expectLater(
      uploadChunked(
        file: f, type: 'reel', chunkSize: 2048, tempDir: dir,
        attempts: 2, retryDelay: Duration.zero,
        onPieceRetry: (piece, attempt, error) => last = error,
        send: (b, p) async {
          n++;
          return {
            'statusCode': 500,
            'body': {'status': 'error', 'message': 'HTTP 500 · text/html · <b>Fatal error</b>'},
          };
        },
      ),
      throwsA(contains('HTTP 500')),
    );
    expect(n, 2);
    expect(describeUploadError(last), contains('text/html'));
  });

  test('a last piece that answers 200 without a source is sent again', () async {
    final f = await make(2048);
    var n = 0;
    final src = await uploadChunked(
      file: f, type: 'reel', chunkSize: 2048, tempDir: dir, retryDelay: Duration.zero,
      send: (b, p) async {
        n++;
        return n == 1
            ? {'statusCode': 200, 'body': {'status': 'success'}}
            : {'statusCode': 200, 'body': {'data': 'videos/2026/11/w.mp4'}};
      },
    );
    expect(src, 'videos/2026/11/w.mp4');
    expect(n, 2);
  });

  test('a stalled piece times out and says so', () async {
    final f = await make(2048);
    await expectLater(
      uploadChunked(
        file: f, type: 'reel', chunkSize: 2048, tempDir: dir,
        attempts: 1, pieceTimeout: const Duration(milliseconds: 30),
        send: (b, p) => Future.delayed(const Duration(seconds: 5), () => {'statusCode': 200}),
      ),
      throwsA(contains('stopped answering')),
    );
  });

  test('every reason a file can fail reads as words, not as a type name', () {
    expect(describeUploadError(null), 'upload failed');
    expect(describeUploadError(const SocketException('Connection reset by peer')),
        contains('connection dropped'));
    expect(describeUploadError(TimeoutException('x', const Duration(seconds: 150))),
        contains('150s'));
    expect(describeUploadError(Exception('boom')), contains('boom'));
  });

  test('a response that is not JSON becomes a readable reason instead of a throw', () {
    final said = nonJsonAnswer(504, 'text/html; charset=utf-8', '<html><body>Gateway Time-out</body></html>');
    expect(said, contains('504'));
    expect(said, contains('text/html'));
    expect(said, contains('Gateway Time-out'));
    expect(nonJsonAnswer(200, '', ''), contains('empty reply'));
  });

  test('final response without a source fails; empty file rejected', () async {
    final f = await make(100);
    await expectLater(
        uploadChunked(
            file: f, type: 'video', tempDir: dir, retryDelay: Duration.zero,
            send: (b, p) async => {'statusCode': 200, 'body': {}}),
        throwsA('the site did not finish the file'));
    final e = File('${dir.path}/e.mp4')..writeAsBytesSync([]);
    await expectLater(uploadChunked(file: e, type: 'video', tempDir: dir, send: (b, p) async => {'statusCode': 200}), throwsA('empty file'));
  });
}
