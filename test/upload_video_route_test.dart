import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/functions.dart';

void main() {
  late File file;
  setUp(() async {
    file = File('${Directory.systemTemp.path}/upload_route_test.mp4');
    await file.writeAsBytes(List<int>.filled(1024, 7));
  });
  tearDown(() async {
    if (await file.exists()) await file.delete();
  });

  test('the direct route wins when it stored the file', () async {
    var chunked = false;
    final src = await uploadVideoSource(
      file: file,
      direct: () async => 'content/uploads/videos/a.mp4',
      chunked: () async {
        chunked = true;
        return 'slow';
      },
    );
    expect(src, 'content/uploads/videos/a.mp4');
    expect(chunked, isFalse, reason: 'the slow route must not run after a good fast one');
  });

  test('a refused direct route falls to the chunked one', () async {
    final src = await uploadVideoSource(
      file: file,
      direct: () async => null,
      chunked: () async => 'content/uploads/videos/b.mp4',
    );
    expect(src, 'content/uploads/videos/b.mp4');
  });

  test('an empty direct answer is a refusal, not a stored file', () async {
    final src = await uploadVideoSource(
      file: file,
      direct: () async => '',
      chunked: () async => 'chunked-wins',
    );
    expect(src, 'chunked-wins');
  });
}
