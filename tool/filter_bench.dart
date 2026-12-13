import 'dart:typed_data';

import 'package:alsrori_app/utilities/call_filters.dart';

/// What a filtered frame costs, in milliseconds, so the answer to "can this hold 24fps" is a
/// number rather than an opinion.
///
/// This times the reference path in `call_filters.dart`: full-resolution RGBA, the blur at full
/// resolution, one frame at a time. It is deliberately the pessimistic version. If it already fits
/// in 41ms at 720x1280 on the machine it runs on, the pipeline has room; if it does not, the plane
/// path is not an optimisation but a requirement.
///
/// Run it on the target hardware, not on a desktop: `dart run tool/filter_bench.dart`.
void main() {
  const width = 720;
  const height = 1280;
  const frames = 5;
  const budgetMs = 1000 / 24;

  final frame = Uint8List(width * height * 4);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final i = (y * width + x) * 4;
      frame[i] = (x * 255 ~/ width);
      frame[i + 1] = (y * 255 ~/ height);
      frame[i + 2] = 128;
      frame[i + 3] = 255;
    }
  }

  print('frame ${width}x$height, ${frame.length ~/ 1024} KB, budget ${budgetMs.toStringAsFixed(1)} ms');
  for (final look in kCallLooks) {
    /* one warm-up frame so the first timing is not the JIT's */
    applyCallLook(frame, width, height, look);
    final watch = Stopwatch()..start();
    for (var i = 0; i < frames; i++) {
      applyCallLook(frame, width, height, look);
    }
    watch.stop();
    final per = watch.elapsedMicroseconds / frames / 1000;
    final verdict = per <= budgetMs ? 'fits' : 'over';
    print('${look.key.padRight(8)} ${per.toStringAsFixed(1)} ms/frame '
        '(${(1000 / per).toStringAsFixed(1)} fps) $verdict');
  }
}
