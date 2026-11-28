import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:alsrori_app/utilities/chunk_upload.dart';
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

  test('final response without a source fails; empty file rejected', () async {
    final f = await make(100);
    await expectLater(uploadChunked(file: f, type: 'video', tempDir: dir, send: (b, p) async => {'statusCode': 200, 'body': {}}), throwsA('upload failed'));
    final e = File('${dir.path}/e.mp4')..writeAsBytesSync([]);
    await expectLater(uploadChunked(file: e, type: 'video', tempDir: dir, send: (b, p) async => {'statusCode': 200}), throwsA('empty file'));
  });
}
