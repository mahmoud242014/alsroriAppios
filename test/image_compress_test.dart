import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/image_compress.dart';

void main() {
  test('avatars and covers keep 800, feed and story photos keep 1600', () {
    expect(imageTargetFor('avatar').maxEdge, 800);
    expect(imageTargetFor('cover').maxEdge, 800);
    expect(imageTargetFor('profile').maxEdge, 800);
    expect(imageTargetFor('post').maxEdge, 1600);
    expect(imageTargetFor('story').maxEdge, 1600);
    expect(imageTargetFor(null).maxEdge, 1600);
    expect(imageTargetFor('post').quality, 88);
  });

  test('a file that is already small is not touched', () {
    expect(shouldTryImageCompression(bytes: 120 * 1024, path: 'a.jpg'), isFalse);
    expect(shouldTryImageCompression(bytes: 4 * 1024 * 1024, path: 'a.jpg'), isTrue);
  });

  test('formats the app cannot re-encode are left alone', () {
    expect(shouldTryImageCompression(bytes: 4 * 1024 * 1024, path: 'a.gif'), isFalse);
    expect(shouldTryImageCompression(bytes: 4 * 1024 * 1024, path: 'a.heic'), isFalse);
    expect(shouldTryImageCompression(bytes: 4 * 1024 * 1024, path: 'a.PNG'), isTrue);
  });

  test('the smaller file wins, and a bigger result is thrown away', () async {
    final dir = Directory.systemTemp.createTempSync('cmp');
    addTearDown(() => dir.deleteSync(recursive: true));
    final original = File('${dir.path}/orig.jpg')..writeAsBytesSync(List.filled(1000, 1));
    final candidate = File('${dir.path}/small.jpg')..writeAsBytesSync(List.filled(400, 1));

    final chosen = pickUploadFile(
        original: original, originalBytes: 1000, candidate: candidate, candidateBytes: 400);
    expect(chosen.path, candidate.path);

    final kept = pickUploadFile(
        original: original, originalBytes: 1000, candidate: candidate, candidateBytes: 1400);
    expect(kept.path, original.path,
        reason: 'the measured case: re-encoding an already tight photo made it bigger');
  });

  test('no candidate means the original goes up', () {
    final original = File('/tmp/whatever.jpg');
    expect(pickUploadFile(original: original, originalBytes: 1000).path, original.path);
    expect(pickUploadFile(original: original, originalBytes: 1000, candidate: null, candidateBytes: 10).path,
        original.path);
  });

  test('the plugin call goes through the seam so the decision can be tested', () async {
    final dir = Directory.systemTemp.createTempSync('cmp2');
    addTearDown(() => dir.deleteSync(recursive: true));
    final source = File('${dir.path}/in.jpg')..writeAsBytesSync(List.filled(10, 2));
    final fake = File('${dir.path}/out.jpg')..writeAsBytesSync(List.filled(5, 3));
    imageCompressor = (f, t) async => fake;
    addTearDown(() => imageCompressor = null);
    final out = await compressForUpload(source, const ImageTarget(maxEdge: 1600, quality: 88));
    expect(out?.path, fake.path);
  });
}
