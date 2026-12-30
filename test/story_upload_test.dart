import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/direct_upload.dart' show uploadDirect;
import 'package:alsrori_app/utilities/functions.dart' show uploadPhotoSource, uploadSourceOf;

/// The story's picture goes up the site's own upload route, and a plain-text 200 is success.
///
/// The site's server measured this route on 29/12: it takes `type` · `handle` · `multiple` · `guid` ·
/// `name` plus the file, and answers with the stored path as **plain text**
/// (`photos/2026/12/alsrori_<hash>.jpg`). The app used to read that answer as an object, which is
/// what made a working upload look like a failure, and it sent pictures down the direct route that
/// only accepts video. Both are checked here without a phone.
void main() {
  late File file;

  setUpAll(() {
    file = File('${Directory.systemTemp.path}/story_upload_probe.png')
      ..writeAsBytesSync(const [137, 80, 78, 71]);
  });

  test('the five fields go up, the file with them, and the answer is read raw', () async {
    String? path;
    Map<String, String>? sent;
    List<String>? files;
    bool? raw;

    final source = await uploadPhotoSource(
      file: file,
      handle: 'story',
      name: 'story_1.png',
      send: (endpoint, body, fileList, rawBody, timeout) async {
        path = endpoint;
        sent = body;
        files = fileList;
        raw = rawBody;
        return {'statusCode': 200, 'body': 'photos/2026/12/alsrori_abc123.png'};
      },
    );

    expect(path, 'data/upload');
    expect(raw, true, reason: 'the answer is a bare path, not an object');
    expect(files, [file.path]);
    expect(sent!.keys.toSet(), {'type', 'handle', 'multiple', 'guid', 'name'});
    expect(sent!['type'], 'photos');
    expect(sent!['handle'], 'story');
    expect(sent!['multiple'], 'false');
    expect(sent!['name'], 'story_1.png');
    expect(sent!['guid'], isNotEmpty);
    /* the whole point: the plain-text path is the source of the story */
    expect(source, 'photos/2026/12/alsrori_abc123.png');
  });

  test('the real answer, a string under data, is the source', () async {
    /* measured live on 30/12: data/upload answers
       {"status":"success","data":"photos/2026/12/alsrori_a09b….png"} — a string, not an object.
       Reading only an object under data threw a successful upload away. */
    final source = await uploadPhotoSource(
      file: file,
      send: (_, __, ___, ____, _____) async => {
        'statusCode': 200,
        'body': '{"status":"success","data":"photos/2026/12/alsrori_a09b06d99a784aeb7b277ae3b39c3f27.png"}',
      },
    );
    expect(source, 'photos/2026/12/alsrori_a09b06d99a784aeb7b277ae3b39c3f27.png');
  });

  test('a JSON answer is read too, so a change of shape does not break it', () async {
    final source = await uploadPhotoSource(
      file: file,
      send: (_, __, ___, ____, _____) async =>
          {'statusCode': 200, 'body': '{"status":"success","data":{"src":"photos/2026/12/x.jpg"}}'},
    );
    expect(source, 'photos/2026/12/x.jpg');
  });

  test('the shared reader takes the plain text, the wrapped object and the src map', () {
    expect(uploadSourceOf({'statusCode': 200, 'body': 'photos/2026/12/a.jpg'}), 'photos/2026/12/a.jpg');
    expect(uploadSourceOf({'statusCode': 200, 'body': '{"data":"photos/2026/12/b.jpg"}'}),
        'photos/2026/12/b.jpg');
    expect(uploadSourceOf({'statusCode': 200, 'body': {'data': 'photos/2026/12/c.jpg'}}),
        'photos/2026/12/c.jpg');
    expect(uploadSourceOf({'statusCode': 200, 'body': {'data': {'src': 'photos/2026/12/d.jpg'}}}),
        'photos/2026/12/d.jpg');
    expect(uploadSourceOf({'statusCode': 400, 'body': '{"message":"نوع غير صالح"}'}), isNull);
    expect(uploadSourceOf({'statusCode': 200, 'body': ''}), isNull);
  });


  test('a video story publishes under videos, with the path confirm answered', () async {
    /* measured live on 30/12: direct/confirm answers
       {"status":"success","data":{"src":"videos/2026/12/x.mp4","size":3041,"kind":"video"}} and
       feed/story/publish takes it as videos=[{"source":"<src>"}]. */
    final sent = <String, dynamic>{};
    final source = await uploadDirect(
      file: file,
      kind: 'video',
      name: 'story_1.mp4',
      call: (endpoint, body) async {
        if (endpoint == 'data/upload/direct/mint') {
          return {
            'statusCode': 200,
            'body': {
              'status': 'success',
              'data': {
                'key': 'videos/2026/12/x.mp4',
                'url': 'https://upload.example/x',
                'mime': 'video/mp4',
              }
            }
          };
        }
        if (endpoint == 'data/upload/direct/confirm') {
          return {
            'statusCode': 200,
            'body': {
              'status': 'success',
              'data': {'src': 'videos/2026/12/x.mp4', 'size': 3041, 'kind': 'video'}
            }
          };
        }
        sent[endpoint] = body;
        return {'statusCode': 200, 'body': 'ok'};
      },
      put: (url, file, mime, {onProgress, timeout = const Duration(minutes: 10)}) async {},
    );
    expect(source, 'videos/2026/12/x.mp4');
  });

  test('a refusal is not a source', () async {
    final source = await uploadPhotoSource(
      file: file,
      send: (_, __, ___, ____, _____) async =>
          {'statusCode': 400, 'body': '{"status":"error","message":"نوع غير صالح"}'},
    );
    expect(source, isNull);
  });

  test('an empty 200 is not a source either', () async {
    final source = await uploadPhotoSource(
      file: file,
      send: (_, __, ___, ____, _____) async => {'statusCode': 200, 'body': '   '},
    );
    expect(source, isNull);
  });
}
