import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/video_prepare.dart';

/// Compression is decided by the link, not by a fixed number.
///
/// Measured 2026-12-30: 36.5 MB reached storage in 1.27 s (28.7 MB/s) while a 1080p re-encode took
/// 27.5 s on a desktop CPU. On a fast link the re-encode is a loss; on a slow one it pays for itself.
void main() {
  const mb = 1024 * 1024;

  test('a fast link sends a 36 MB clip as it is', () {
    expect(planVideoUpload(bytes: 36 * mb, mbps: 28.7, width: 1920, height: 1080),
        VideoPlan.sendAsIs);
  });

  test('a slow link compresses it to 720p', () {
    expect(planVideoUpload(bytes: 36 * mb, mbps: 0.5, width: 1920, height: 1080),
        VideoPlan.compress720);
  });

  test('an unmeasured session is treated as a slow link', () {
    expect(planVideoUpload(bytes: 20 * mb, mbps: 0), VideoPlan.compress720);
  });

  test('nothing over 50 MB leaves uncompressed, however fast the link', () {
    expect(planVideoUpload(bytes: 60 * mb, mbps: 100, width: 1920, height: 1080),
        VideoPlan.compress720);
  });

  test('a 4K clip on a fast link is brought to 1080p, not to 720p', () {
    expect(planVideoUpload(bytes: 30 * mb, mbps: 20, width: 3840, height: 2160),
        VideoPlan.compress1080);
  });

  test('a small clip on a slow link is still left alone', () {
    expect(planVideoUpload(bytes: 2 * mb, mbps: 0.5, width: 720, height: 1280),
        VideoPlan.sendAsIs);
  });
}
