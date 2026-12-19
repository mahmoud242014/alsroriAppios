import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/upload_job.dart';
import 'package:alsrori_app/utilities/upload_worker.dart';

/// The background worker has to do exactly what the composer does, with nothing on screen to
/// explain a mistake: every file through the site's own upload route, then the publish call.
void main() {
  const photoA = UploadJobFile(path: '/tmp/a.jpg', kind: 'photos', name: 'a.jpg');
  const photoB = UploadJobFile(path: '/tmp/b.jpg', kind: 'photos', name: 'b.jpg');
  const clip = UploadJobFile(path: '/tmp/c.mp4', kind: 'video', name: 'c.mp4');

  UploadJob job(List<UploadJobFile> files) => UploadJob(
        files: files,
        publish: const {'message': 'hello', 'privacy': 'public'},
        token: 'token',
        lang: 'ar',
      );

  test('sends every file, then publishes with the sources in the chosen order', () async {
    final calls = <String>[];
    final publishBody = <String, String>{};
    final result = await runUploadJob(
      job([photoA, photoB, clip]),
      send: (endpoint, {fields, filePath, onProgress}) async {
        calls.add(endpoint);
        if (endpoint == 'data/upload') {
          onProgress?.call(10, 10);
          return {'statusCode': 200, 'data': 'src-${fields!['name']}'};
        }
        publishBody.addAll(fields ?? const {});
        return {'statusCode': 200};
      },
    );
    expect(calls, ['data/upload', 'data/upload', 'data/upload', 'feed/post/publish']);
    expect(publishBody['photos'], 'src-a.jpg,src-b.jpg');
    expect(publishBody['video'], 'src-c.mp4');
    expect(publishBody['message'], 'hello');
    expect(result.ok, isTrue);
    expect(result.published, isTrue);
    expect(result.uploaded, 3);
  });

  test('a video goes direct first; the host path only carries it when direct gives nothing',
      () async {
    final calls = <String>[];
    final notes = <String>[];
    final result = await runUploadJob(
      job([clip]),
      direct: (f, onProgress, {onNote}) async {
        calls.add('direct:${f.kind}');
        onProgress?.call(50, 100);
        return null; /* the direct route could not do it: the host must take over */
      },
      onNote: notes.add,
      send: (endpoint, {fields, filePath, onProgress}) async {
        calls.add(endpoint);
        return endpoint == 'data/upload'
            ? {'statusCode': 200, 'data': 'src-host.mp4'}
            : {'statusCode': 200};
      },
    );
    expect(calls, ['direct:video', 'data/upload', 'feed/post/publish']);
    expect(result.ok, isTrue);
    expect(result.uploaded, 1);
    expect(notes, isEmpty);
  });

  test('a direct source is used as-is, with no host upload for that file', () async {
    final calls = <String>[];
    final publish = <String, String>{};
    final result = await runUploadJob(
      job([clip]),
      direct: (f, onProgress, {onNote}) async => 'uploads/2026/12/reel.mp4',
      send: (endpoint, {fields, filePath, onProgress}) async {
        calls.add(endpoint);
        publish.addAll(fields ?? const {});
        return {'statusCode': 200};
      },
    );
    expect(calls, ['feed/post/publish']);
    expect(publish['video'], 'uploads/2026/12/reel.mp4');
    expect(result.ok, isTrue);
  });

  test('a direct route that throws is silent and the host still sends the file', () async {
    final calls = <String>[];
    final result = await runUploadJob(
      job([clip]),
      direct: (f, onProgress, {onNote}) async => throw StateError('mint exploded'),
      send: (endpoint, {fields, filePath, onProgress}) async {
        calls.add(endpoint);
        return endpoint == 'data/upload'
            ? {'statusCode': 200, 'data': 'src-host.mp4'}
            : {'statusCode': 200};
      },
    );
    expect(calls, ['data/upload', 'feed/post/publish']);
    expect(result.ok, isTrue);
  });

  test('a photo never takes the direct route', () async {
    var directCalled = false;
    await runUploadJob(
      job([photoA]),
      direct: (f, onProgress, {onNote}) async {
        directCalled = true;
        return 'x';
      },
      send: (endpoint, {fields, filePath, onProgress}) async => endpoint == 'data/upload'
          ? {'statusCode': 200, 'data': 'src-a.jpg'}
          : {'statusCode': 200},
    );
    expect(directCalled, isFalse);
  });

  test('a file the site already holds is never sent again', () async {
    final sent = <String>[];
    final result = await runUploadJob(
      job([photoA, photoB]),
      check: (f) async =>
          f.path == photoA.path ? const UploadJobFile(path: 'held/a.jpg', kind: 'photos', name: 'a.jpg') : null,
      send: (endpoint, {fields, filePath, onProgress}) async {
        sent.add(endpoint == 'data/upload' ? fields!['name']! : endpoint);
        return endpoint == 'data/upload'
            ? {'statusCode': 200, 'data': 'src-${fields!['name']}'}
            : {'statusCode': 200};
      },
    );
    expect(sent, ['b.jpg', 'feed/post/publish']);
    expect(result.ok, isTrue);
    expect(result.uploaded, 2);
  });

  test('a refused upload stops before anything is published', () async {
    var published = false;
    final result = await runUploadJob(
      job([photoA, photoB]),
      send: (endpoint, {fields, filePath, onProgress}) async {
        if (endpoint == 'feed/post/publish') {
          published = true;
          return {'statusCode': 200};
        }
        if (fields!['name'] == 'b.jpg') {
          return {'statusCode': 400, 'message': 'The file is too large, the limit is 8 MB'};
        }
        return {'statusCode': 200, 'data': 'src-a.jpg'};
      },
    );
    expect(published, isFalse);
    expect(result.ok, isFalse);
    expect(result.published, isFalse);
    expect(result.message, 'The file is too large, the limit is 8 MB');
    expect(result.uploaded, 1);
  });

  test('a refused publish is reported as not published, with the site sentence', () async {
    final result = await runUploadJob(
      job([photoA]),
      send: (endpoint, {fields, filePath, onProgress}) async => endpoint == 'data/upload'
          ? {'statusCode': 200, 'data': 'src-a.jpg'}
          : {'statusCode': 403, 'message': 'audience_not_available'},
    );
    expect(result.ok, isFalse);
    expect(result.published, isFalse);
    expect(result.message, 'audience_not_available');
  });

  test('a job survives the trip through the file it is stored in', () {
    final back = UploadJob.decode(job([photoA, clip]).encode())!;
    expect(back.files.length, 2);
    expect(back.files.first.kind, 'photos');
    expect(back.files.last.path, '/tmp/c.mp4');
    expect(back.publish['message'], 'hello');
    expect(back.token, 'token');
    expect(UploadJob.decode('not json'), isNull);
  });

  test('the background sends video straight to storage, with the kind the job carries', () async {
    final seen = <String>[];
    final result = await runUploadJob(
      job([const UploadJobFile(path: '/tmp/r.mp4', kind: 'reel', name: 'r.mp4')]),
      direct: (f, onProgress, {onNote}) async {
        seen.add('direct:${f.kind}');
        return 'content/uploads/reels/r.mp4';
      },
      send: (endpoint, {fields, filePath, onProgress}) async => {'statusCode': 200},
    );
    expect(seen, ['direct:video'],
        reason: 'the site has no reel upload type: a reel is minted as video');
    expect(result.ok, isTrue);
    expect(result.published, isTrue);
  });

  test('a reel goes up the host route as video, and is published as a reel', () async {
    final sent = <Map<String, String>>[];
    final result = await runUploadJob(
      UploadJob(
        files: const [UploadJobFile(path: '/tmp/r.mp4', kind: 'reel', name: 'r.mp4')],
        publish: const {'message': 'hello', 'privacy': 'public'},
        token: 'token',
        lang: 'ar',
        videoKind: 'reel',
      ),
      direct: (f, onProgress, {onNote}) async {
        onNote?.call('mint refused: HTTP 400');
        return null;
      },
      send: (endpoint, {fields, filePath, onProgress}) async {
        if (fields != null) sent.add(fields);
        return {'statusCode': 200, 'data': 'content/uploads/2026/12/r.mp4'};
      },
    );
    expect(result.ok, isTrue);
    final upload = sent.firstWhere((f) => f['name'] == 'r.mp4');
    expect(upload['type'], 'video', reason: 'the site refuses any other type');
    expect(upload['handle'], 'publisher-video');
    expect(sent.last['reel'], 'content/uploads/2026/12/r.mp4',
        reason: 'the post itself is still a reel');
  });

  test('a failed background upload says which route ran, not just that it failed', () async {
    final result = await runUploadJob(
      job([const UploadJobFile(path: '/tmp/r.mp4', kind: 'reel', name: 'r.mp4')]),
      direct: (f, onProgress, {onNote}) async {
        onNote?.call('mint refused: HTTP 400: can_upload_videos is off');
        return null;
      },
      send: (endpoint, {fields, filePath, onProgress}) async =>
          {'statusCode': 500, 'body': {'weird': 'assembly failed'}},
    );
    expect(result.ok, isFalse);
    expect(result.message, contains('assembly failed'), reason: 'the site\'s own answer');
    expect(result.message, contains('site\'s upload route'), reason: 'which route ran');
    expect(result.message, contains('mint refused'), reason: 'why the fast route was skipped');
  });

  test('a straight-to-storage send that fails at publish still says it went to storage', () async {
    final result = await runUploadJob(
      job([const UploadJobFile(path: '/tmp/r.mp4', kind: 'reel', name: 'r.mp4')]),
      direct: (f, onProgress, {onNote}) async => 'content/uploads/reels/r.mp4',
      send: (endpoint, {fields, filePath, onProgress}) async =>
          endpoint == 'feed/post/publish' ? {'statusCode': 403, 'message': 'audience_not_available'} : {'statusCode': 200},
    );
    expect(result.ok, isFalse);
    expect(result.message, contains('audience_not_available'));
    expect(result.message, contains('straight to storage'));
  });
}
