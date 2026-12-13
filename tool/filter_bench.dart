import 'dart:typed_data';

import 'package:alsrori_app/utilities/call_filters.dart';
import 'package:alsrori_app/utilities/call_filters_i420.dart';

/// What a filtered frame costs, in milliseconds, so the answer to "can this hold 24fps" is a
/// number rather than an opinion.
///
/// Two paths are timed, because they answer two different questions:
///
/// * the reference path, full resolution RGBA, which is the definition of each look and the number
///   that ruled it out;
/// * the plane path, which is what the app would actually use: the colour steps composed into one
///   integer matrix on the Y, U and V planes, and the blur on half-resolution luma.
///
/// The plane number includes the copy into a single interleaved buffer, because that copy is what
/// `pushVideoFrame` is handed and it is part of the frame's cost. It does not include the SDK's own
/// work on its thread, which cannot be timed from here and is the same for every look.
///
/// Run it on the target hardware, not on a desktop: `dart run tool/filter_bench.dart`.
void main() {
  const width = 720;
  const height = 1280;
  const frames = 5;
  const budgetMs = 1000 / 24;
  final cw = (width + 1) ~/ 2;
  final ch = (height + 1) ~/ 2;

  final rgba = Uint8List(width * height * 4);
  final planeY = Uint8List(width * height);
  final planeU = Uint8List(cw * ch);
  final planeV = Uint8List(cw * ch);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final i = (y * width + x) * 4;
      rgba[i] = (x * 255 ~/ width);
      rgba[i + 1] = (y * 255 ~/ height);
      rgba[i + 2] = 128;
      rgba[i + 3] = 255;
      planeY[y * width + x] = (x * 219 ~/ width + 16).clamp(16, 235);
    }
  }
  planeU.fillRange(0, planeU.length, 110);
  planeV.fillRange(0, planeV.length, 140);
  final frame = YuvFrame(y: planeY, u: planeU, v: planeV, width: width, height: height);

  print('frame ${width}x$height, budget ${budgetMs.toStringAsFixed(1)} ms per frame at 24fps');
  print('');
  print('reference path (RGBA, full resolution)');
  for (final look in kCallLooks) {
    applyCallLook(rgba, width, height, look);
    final watch = Stopwatch()..start();
    for (var i = 0; i < frames; i++) {
      applyCallLook(rgba, width, height, look);
    }
    watch.stop();
    _line(look.key, watch.elapsedMicroseconds / frames / 1000, budgetMs);
  }

  print('');
  print('plane path (YUV 4:2:0, composed matrix, luma blur at half resolution, plus the push copy)');
  final pushBuffer = Uint8List(planeY.length + planeU.length + planeV.length);
  for (final look in kCallLooks) {
    applyCallLookI420(frame, look);
    final watch = Stopwatch()..start();
    for (var i = 0; i < frames; i++) {
      final out = applyCallLookI420(frame, look);
      /* the layout pushVideoFrame takes: Y, then U, then V, in one buffer */
      pushBuffer.setRange(0, out.y.length, out.y);
      pushBuffer.setRange(out.y.length, out.y.length + out.u.length, out.u);
      pushBuffer.setRange(out.y.length + out.u.length, pushBuffer.length, out.v);
    }
    watch.stop();
    _line(look.key, watch.elapsedMicroseconds / frames / 1000, budgetMs);
  }
}

void _line(String key, double perFrameMs, double budgetMs) {
  final verdict = perFrameMs <= budgetMs ? 'fits' : 'over';
  print('${key.padRight(8)} ${perFrameMs.toStringAsFixed(1)} ms/frame '
      '(${(1000 / perFrameMs).toStringAsFixed(1)} fps) $verdict');
}
