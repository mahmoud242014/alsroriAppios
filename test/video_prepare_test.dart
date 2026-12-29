import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:video_compress/video_compress.dart';

import 'package:alsrori_app/utilities/video_prepare.dart';

/// Shrinking a reel before it goes up, without ever being the reason it does not publish.
///
/// The site's storage is fast; the minutes are the phone's uplink. These tests cover the decision,
/// the two ways the encoder can disappoint (nothing back, a bigger file), and the promise that a
/// failure leaves the original in place.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('video_prepare'));
  tearDown(() => dir.deleteSync(recursive: true));

  File make(String name, int bytes) {
    final f = File('${dir.path}/$name');
    f.writeAsBytesSync(List<int>.filled(bytes, 9));
    return f;
  }

  test('the decision: over 1080p or over the floor is worth re-encoding', () {
    expect(shouldCompressVideo(bytes: 15 * 1024 * 1024, width: 1920, height: 1080), isTrue);
    expect(shouldCompressVideo(bytes: 2 * 1024 * 1024, width: 3840, height: 2160), isTrue);
    expect(shouldCompressVideo(bytes: 2 * 1024 * 1024, width: 1280, height: 720), isFalse);
    expect(shouldCompressVideo(bytes: 900 * 1024, width: 1080, height: 1920), isFalse);
    /* nothing known about the picture: the size alone decides */
    expect(shouldCompressVideo(bytes: 20 * 1024 * 1024), isTrue);
  });

  test('a small 720p clip is sent as it is, and the encoder is never called', () async {
    final original = make('small.mp4', 2 * 1024 * 1024);
    var encoded = 0;
    final out = await prepareVideoForUpload(
      original,
      probe: (p) async => MediaInfo(path: p, width: 1280, height: 720),
      encode: (p, q) async {
        encoded++;
        return MediaInfo(path: p);
      },
    );
    expect(encoded, 0);
    expect(out.compressed, isFalse);
    expect(out.file.path, original.path);
    expect(out.bytes, out.originalBytes);
  });

  test('a 15 MB 4K clip comes back smaller, and the summary says both numbers', () async {
    final original = make('big.mp4', 15 * 1024 * 1024);
    final made = make('big_out.mp4', 5 * 1024 * 1024);
    final out = await prepareVideoForUpload(
      original,
      probe: (p) async => MediaInfo(path: p, width: 3840, height: 2160),
      encode: (p, q) async {
        expect(q, VideoQuality.Res1920x1080Quality, reason: 'never above 1080p');
        return MediaInfo(path: made.path, width: 1920, height: 1080);
      },
    );
    expect(out.compressed, isTrue);
    expect(out.file.path, made.path);
    expect(out.savedBytes, 10 * 1024 * 1024);
    expect(out.summary.contains('15.0 MB → 5.0 MB'), isTrue);
  });

  test('a re-encode that came out bigger is thrown away', () async {
    final original = make('a.mp4', 7 * 1024 * 1024);
    final made = make('a_out.mp4', 9 * 1024 * 1024);
    final out = await prepareVideoForUpload(
      original,
      probe: (p) async => MediaInfo(path: p, width: 3840, height: 2160),
      encode: (p, q) async => MediaInfo(path: made.path),
    );
    expect(out.compressed, isFalse);
    expect(out.file.path, original.path);
    expect(out.note, 'the re-encode was not smaller');
  });

  test('an encoder that fails leaves the original to upload', () async {
    final original = make('b.mp4', 12 * 1024 * 1024);
    final out = await prepareVideoForUpload(
      original,
      probe: (p) async => MediaInfo(path: p, width: 3840, height: 2160),
      encode: (p, q) async => throw StateError('no codec'),
    );
    expect(out.compressed, isFalse);
    expect(out.file.path, original.path);
    expect(out.note.startsWith('compression failed'), isTrue);
  });

  test('an encoder that answers with no path changes nothing', () async {
    final original = make('c.mp4', 12 * 1024 * 1024);
    final out = await prepareVideoForUpload(
      original,
      probe: (p) async => MediaInfo(path: p, width: 3840, height: 2160),
      encode: (p, q) async => null,
    );
    expect(out.compressed, isFalse);
    expect(out.file.path, original.path);
    expect(out.note, 'the encoder gave nothing back');
  });
}
