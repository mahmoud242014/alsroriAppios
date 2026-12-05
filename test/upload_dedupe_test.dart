import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:crypto/crypto.dart';

import 'package:alsrori_app/utilities/upload_dedupe.dart';

/// POST data/upload/check lets the composer skip a chunked upload when the site already holds the
/// file. Every failure path has to fall back to a normal upload: the check is an optimisation.
void main() {
  late Directory dir;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('dedupe');
  });
  tearDown(() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  Future<File> file(List<int> bytes) async {
    final f = File('${dir.path}/v.mov');
    await f.writeAsBytes(bytes);
    return f;
  }

  test('the hash is the file sha256 and a found answer carries the stored source', () async {
    final f = await file(List<int>.generate(200000, (i) => i % 251));
    final sent = <Map<String, dynamic>>[];
    uploadCheckSender = (body) async {
      sent.add(body);
      return {
        'statusCode': 200,
        'body': {
          'status': 'success',
          'data': {
            'found': true,
            'src': 'videos/2026/12/alsrori_x.mov',
            'kind': 'video',
            'size': 200000,
            'name': 'x.mov',
            'type': 'video/quicktime',
            'thumbnail': 'photos/2026/12/x.jpg',
          },
        },
      };
    };
    final hit = await checkUploaded(f, 'video');
    expect(hit?.found, isTrue);
    expect(hit?.src, 'videos/2026/12/alsrori_x.mov');
    expect(hit?.thumbnail, 'photos/2026/12/x.jpg');
    expect(sent.single['sha256'], sha256.convert(await f.readAsBytes()).toString());
    expect(sent.single['sha256'], matches(RegExp(r'^[0-9a-f]{64}$')));
    expect(sent.single['size'], 200000);
    expect(sent.single['kind'], 'video');
  });

  test('not found is a plain miss, not an error', () async {
    final f = await file([1, 2, 3, 4]);
    uploadCheckSender = (body) async => {
          'statusCode': 200,
          'body': {
            'status': 'success',
            'data': {'found': false}
          },
        };
    final hit = await checkUploaded(f, 'reel');
    expect(hit?.found, isFalse);
  });

  test('a 400, an auth failure, a bad body or a thrown error all mean upload normally', () async {
    final f = await file([9, 9, 9]);
    for (final answer in <Future<Map<String, dynamic>> Function(Map<String, dynamic>)>[
      (b) async => {'statusCode': 400, 'body': {'status': 'error'}},
      (b) async => {'statusCode': 403, 'body': {'status': 'error'}},
      (b) async => {'statusCode': 200, 'body': 'not json'},
      (b) async => {'statusCode': 200, 'body': {'data': {'found': true, 'src': ''}}},
      (b) async => throw Exception('socket closed'),
    ]) {
      uploadCheckSender = answer;
      expect(await checkUploaded(f, 'video'), isNull);
    }
  });

  test('an empty file is never checked', () async {
    final f = await file(const []);
    var called = 0;
    uploadCheckSender = (b) async {
      called++;
      return {'statusCode': 200, 'body': {'data': {'found': false}}};
    };
    expect(await checkUploaded(f, 'video'), isNull);
    expect(called, 0);
  });

  test('a body delivered as a JSON string parses the same way', () async {
    final f = await file([5, 5, 5]);
    uploadCheckSender = (b) async => {
          'statusCode': 200,
          'body': jsonEncode({
            'data': {'found': true, 'src': 'videos/x.mov'}
          }),
        };
    final hit = await checkUploaded(f, 'video');
    expect(hit?.src, 'videos/x.mov');
  });
}
