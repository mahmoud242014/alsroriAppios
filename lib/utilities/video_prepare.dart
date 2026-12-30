import 'dart:io';

import 'package:video_compress/video_compress.dart';

/// Shrinking a video before it leaves the phone.
///
/// The site's storage is fast (the server measured a 15 MB transfer to R2 at 2.39 s); the minutes
/// are spent on the phone's own uplink. A 15 MB reel at 1080p and roughly 2.5 Mbps is 4–6 MB with
/// nothing visible lost, so the phone re-encodes first and the upload carries a third of the bytes.
///
/// Three rules, and they are the whole contract:
/// - never bigger than 1080p, and never upscaled: a 720p clip stays 720p;
/// - a clip that is already small and already 1080p or less is sent as it is;
/// - anything that goes wrong leaves the original file in place. Compression is an optimization and
///   must never be the reason a reel does not publish.
class PreparedVideo {
  const PreparedVideo({
    required this.file,
    required this.originalBytes,
    required this.bytes,
    required this.compressed,
    this.note = '',
    this.elapsed = Duration.zero,
  });

  final File file;
  final int originalBytes;
  final int bytes;
  final bool compressed;
  final String note;
  final Duration elapsed;

  /// Bytes saved, 0 when nothing was re-encoded.
  int get savedBytes => originalBytes > bytes ? originalBytes - bytes : 0;

  /// The line the log and the upload row can carry: `15.4 MB → 5.1 MB in 12.3 s`.
  String get summary {
    final from = (originalBytes / (1024 * 1024)).toStringAsFixed(1);
    final to = (bytes / (1024 * 1024)).toStringAsFixed(1);
    if (!compressed) return '$from MB kept as it is${note.isEmpty ? '' : ' · $note'}';
    return '$from MB → $to MB in ${(elapsed.inMilliseconds / 1000).toStringAsFixed(1)} s';
  }
}

/// The site's ceiling on a phone clip: 1080p, which is also where a reel stops looking sharper.
const int kVideoMaxLongEdge = 1920;

/// Below this a re-encode costs more than it saves.
const int kVideoCompressFloorBytes = 6 * 1024 * 1024;

/// What to do with a clip before it leaves the phone, decided by the network it is leaving on.
enum VideoPlan { sendAsIs, compress720, compress1080 }

/// The uplink above which a re-encode costs more time than it saves.
///
/// Measured 2026-12-30 against the site: 36.5 MB reached storage in 1.27 s (≈28.7 MB/s), while a
/// 1080p re-encode of the same clip took 27.5 s on a desktop CPU and more on a phone. On that link
/// compressing 36.5 MB to 16.7 MB saves 0.7 s of upload and costs half a minute. On a 3G uplink the
/// same 20 MB is 40 s, so the re-encode pays for itself many times over.
const double kFastUplinkMbps = 5.0;

/// The largest clip that may leave uncompressed, whatever the link says.
const int kMaxUncompressedBytes = 50 * 1024 * 1024;

/// The plan for one clip: [mbps] is the uplink measured on this session, 0 when nothing has been
/// measured yet (the first clip of a session), which is treated as a slow link - compressing costs
/// seconds, sending a file the phone cannot upload costs the post.
VideoPlan planVideoUpload({
  required int bytes,
  required double mbps,
  int? width,
  int? height,
  bool compressionAvailable = true,
}) {
  if (!compressionAvailable || bytes <= 0) return VideoPlan.sendAsIs;
  if (bytes > kMaxUncompressedBytes) return VideoPlan.compress720;
  final long = width == null || height == null ? 0 : (width > height ? width : height);
  if (mbps > kFastUplinkMbps && long <= kVideoMaxLongEdge) return VideoPlan.sendAsIs;
  if (mbps > kFastUplinkMbps && long > kVideoMaxLongEdge) return VideoPlan.compress1080;
  /* a slow link, or no measurement yet */
  return long > kVideoMaxLongEdge || bytes > kVideoCompressFloorBytes
      ? VideoPlan.compress720
      : VideoPlan.sendAsIs;
}

/// Whether a clip should be re-encoded, given what the phone says about it.
///
/// Kept apart from the encoder so the decision is testable without a phone: [width] and [height] are
/// the decoded dimensions, [bytes] the file size.
bool shouldCompressVideo({required int bytes, int? width, int? height}) {
  final long = width == null || height == null ? 0 : (width > height ? width : height);
  if (long > kVideoMaxLongEdge) return true;
  return bytes > kVideoCompressFloorBytes;
}

/// The quality that never grows the picture: 1080p for anything larger, and the same preset for a
/// heavy file that is already small on screen (the bitrate is what comes down there).
VideoQuality qualityForVideo({int? width, int? height}) => VideoQuality.Res1920x1080Quality;

/// Re-encodes [original] when it is worth it, and hands back the file to upload.
///
/// [onStage] says which half of the work is running (`preparing` / `uploading` is the caller's own
/// word for the second), [onProgress] is 0..1 inside the re-encode. Replaceable encoder for tests.
Future<PreparedVideo> prepareVideoForUpload(
  File original, {
  /// What the network says to do with this clip; null keeps the size-only rule.
  VideoPlan? plan,
  void Function(double progress)? onProgress,
  Future<MediaInfo?> Function(String path)? probe,
  Future<MediaInfo?> Function(String path, VideoQuality quality)? encode,
  Future<void> Function()? stop,
}) async {
  final originalBytes = await _lengthOrZero(original);
  final watch = Stopwatch()..start();
  try {
    final info = await (probe ?? (p) => VideoCompress.getMediaInfo(p))(original.path);
    final width = info?.width;
    final height = info?.height;
    final decided = plan ?? (shouldCompressVideo(bytes: originalBytes, width: width, height: height)
        ? VideoPlan.compress1080
        : VideoPlan.sendAsIs);
    if (decided == VideoPlan.sendAsIs) {
      return PreparedVideo(
        file: original,
        originalBytes: originalBytes,
        bytes: originalBytes,
        compressed: false,
        note: 'already small enough',
      );
    }
    Subscription? watch2;
    try {
      watch2 = VideoCompress.compressProgress$
          .subscribe((value) => onProgress?.call((value / 100).clamp(0.0, 1.0)));
    } catch (_) {
      /* the progress channel is a nicety: a failed subscription must not stop the encode */
    }
    MediaInfo? out;
    try {
      out = await (encode ?? (p, q) => VideoCompress.compressVideo(p, quality: q))(
        original.path,
        decided == VideoPlan.compress720
            ? VideoQuality.Res1280x720Quality
            : qualityForVideo(width: width, height: height),
      );
    } finally {
      watch2?.unsubscribe();
    }
    try {
      await VideoCompress.deleteAllCache();
    } catch (_) {
      /* housekeeping only: a cache the platform will not clear is not a failed upload */
    }
    final path = out?.path;
    if (path == null || path.isEmpty) {
      return PreparedVideo(
        file: original,
        originalBytes: originalBytes,
        bytes: originalBytes,
        compressed: false,
        note: 'the encoder gave nothing back',
        elapsed: watch.elapsed,
      );
    }
    final made = File(path);
    final bytes = await _lengthOrZero(made);
    /* a re-encode that came out bigger is not worth sending */
    if (bytes <= 0 || bytes >= originalBytes) {
      return PreparedVideo(
        file: original,
        originalBytes: originalBytes,
        bytes: originalBytes,
        compressed: false,
        note: 'the re-encode was not smaller',
        elapsed: watch.elapsed,
      );
    }
    return PreparedVideo(
      file: made,
      originalBytes: originalBytes,
      bytes: bytes,
      compressed: true,
      elapsed: watch.elapsed,
    );
  } catch (e) {
    /* never the reason a reel does not publish */
    return PreparedVideo(
      file: original,
      originalBytes: originalBytes,
      bytes: originalBytes,
      compressed: false,
      note: 'compression failed: $e',
      elapsed: watch.elapsed,
    );
  }
}

Future<int> _lengthOrZero(File file) async {
  try {
    return await file.length();
  } catch (_) {
    return 0;
  }
}
