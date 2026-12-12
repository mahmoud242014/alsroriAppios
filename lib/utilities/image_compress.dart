import 'dart:io';

import 'package:flutter_image_compress/flutter_image_compress.dart';

/// Shrinking a photo before it leaves the phone.
///
/// The rule is not "always compress": an image that is already small comes back bigger when it is
/// re-encoded at a high quality, which is what happened when the three files from his own library
/// were measured (two of them grew by about 40 percent). So the app compresses, compares, and
/// uploads whichever file is smaller. A camera photo shrinks a lot; a file that is already tight
/// goes through untouched.
class ImageTarget {
  /// The longest edge the result may keep. Portrait stays portrait: only the long edge is capped.
  final int maxEdge;

  /// JPEG quality. 88 is the number the user set: high enough that the difference is invisible on
  /// a dark or high-detail photo, which is where a lower number shows first.
  final int quality;

  const ImageTarget({required this.maxEdge, required this.quality});
}

/// Below this the app does not even try, because there is nothing to win.
const int imageCompressFloorBytes = 300 * 1024;

const Set<String> _avatarHandles = {
  'avatar',
  'profile',
  'profile_picture',
  'cover',
  'page',
  'group',
  'event',
  'blog',
};

/// What a given upload handle is allowed to keep: small for the pictures that are shown as
/// avatars and covers, the full feed size for everything else.
ImageTarget imageTargetFor(String? handle) {
  final h = (handle ?? '').toLowerCase().trim();
  return _avatarHandles.contains(h)
      ? const ImageTarget(maxEdge: 800, quality: 88)
      : const ImageTarget(maxEdge: 1600, quality: 88);
}

/// Whether this file is worth compressing at all: big enough to win, and a format we handle.
bool shouldTryImageCompression({required int bytes, required String path}) {
  if (bytes <= imageCompressFloorBytes) return false;
  final p = path.toLowerCase();
  return p.endsWith('.jpg') || p.endsWith('.jpeg') || p.endsWith('.png') || p.endsWith('.webp');
}

/// The file to upload: the compressed one only when it is genuinely smaller.
File pickUploadFile({
  required File original,
  required int originalBytes,
  File? candidate,
  int? candidateBytes,
}) {
  if (candidate == null || candidateBytes == null) return original;
  if (candidateBytes <= 0 || candidateBytes >= originalBytes) return original;
  return candidate;
}

/// Seam for tests: the plugin needs a device, so the decision above is tested and this is not.
Future<File?> Function(File source, ImageTarget target)? imageCompressor;

/// Compresses [source] to [target], keeping orientation. Returns null when the plugin cannot do it,
/// in which case the caller uploads the original.
Future<File?> compressForUpload(File source, ImageTarget target) async {
  final override = imageCompressor;
  if (override != null) return override(source, target);
  final lower = source.path.toLowerCase();
  final png = lower.endsWith('.png');
  final dir = Directory.systemTemp;
  final out = File('${dir.path}/cmp_${DateTime.now().microsecondsSinceEpoch}'
      '${png ? '.png' : '.jpg'}');
  try {
    final result = await FlutterImageCompress.compressAndGetFile(
      source.path,
      out.path,
      quality: target.quality,
      minWidth: target.maxEdge,
      minHeight: target.maxEdge,
      /* the camera's own rotation lives in the EXIF block: keeping it means a portrait photo stays
         upright instead of arriving on its side */
      keepExif: true,
      format: png ? CompressFormat.png : CompressFormat.jpeg,
    );
    if (result == null) return null;
    final f = File(result.path);
    return await f.exists() ? f : null;
  } catch (_) {
    return null;
  }
}
