/// The seven call looks from the site, and the colour maths behind them.
///
/// The site draws each camera frame into a canvas carrying a CSS filter string
/// (`alsrori-filters.js`), and the canvas is what goes on the wire, so the far end receives
/// filtered pixels rather than a local effect. The app has to produce the same pixels, which
/// means doing what the CSS filter functions do instead of inventing a look that is nearly right.
///
/// Two things in the site's file are easy to get wrong:
///
/// * it also carries a per-pixel matrix, but only for browsers without `ctx.filter`. Chrome has
///   `ctx.filter`, so the CSS maths is the picture his users see. The matrix is a reference, not
///   the target.
/// * `تنعيم` and `تنعيم قوي` are not just a blur. After the filtered frame the site draws the
///   sharp, unfiltered frame on top at 42% and 54%, so eyes and beard survive and only the pores
///   go. A blur alone is a different look.
///
/// The maths follows the Filter Effects spec matrices, in sRGB, clamped after every function the
/// way a browser clamps after each filter primitive. Clamping between steps matters: `إشراق` on a
/// white pixel is 247, not 255, because brightness(1.14) saturates before contrast(.94) pulls it
/// back down.
///
/// Pure Dart on purpose: no Flutter import, so the maths is unit-testable against the site's own
/// numbers and can run inside an isolate when the frame path needs it.
library;

import 'dart:math' as math;
import 'dart:typed_data';

/// One CSS filter function, with the argument the site gives it.
enum FilterOp { saturate, sepia, grayscale, hueRotate, brightness, contrast }

class FilterStep {
  const FilterStep(this.op, this.value);

  final FilterOp op;
  final double value;

  @override
  String toString() => '${op.name}($value)';
}

/// One of the site's looks: an ordered list of filter functions, the blur that comes before them,
/// and the weight of the filtered frame when the sharp frame is laid back over it.
class CallLook {
  const CallLook({
    required this.key,
    required this.label,
    this.steps = const <FilterStep>[],
    this.blurSigma = 0,
    this.smooth = 0,
  });

  /// The key the site uses, and the only thing that identifies a look.
  final String key;

  /// The Arabic label the site shows on its chips.
  final String label;

  final List<FilterStep> steps;

  /// `blur(<length>)` in CSS, where the length is the Gaussian's standard deviation. Applied
  /// before the colour steps, which is the order the site writes them in.
  final double blurSigma;

  /// Weight of the filtered frame; the sharp frame goes on top at `1 - smooth`.
  final double smooth;

  bool get isNone => key == 'none';
}

/// The site's list, in the site's order, with the site's labels and CSS values
/// (`includes/assets/js/alsrori-filters.js`).
const List<CallLook> kCallLooks = <CallLook>[
  CallLook(key: 'none', label: 'بدون'),
  CallLook(
    key: 'warm',
    label: 'دافئ',
    steps: <FilterStep>[
      FilterStep(FilterOp.saturate, 1.22),
      FilterStep(FilterOp.sepia, 0.2),
      FilterStep(FilterOp.contrast, 1.05),
      FilterStep(FilterOp.brightness, 1.05),
    ],
  ),
  CallLook(
    key: 'cool',
    label: 'بارد',
    steps: <FilterStep>[
      FilterStep(FilterOp.saturate, 1.12),
      FilterStep(FilterOp.hueRotate, -12),
      FilterStep(FilterOp.brightness, 1.04),
    ],
  ),
  CallLook(
    key: 'glow',
    label: 'إشراق',
    steps: <FilterStep>[
      FilterStep(FilterOp.brightness, 1.14),
      FilterStep(FilterOp.contrast, 0.94),
      FilterStep(FilterOp.saturate, 1.14),
    ],
  ),
  CallLook(
    key: 'bw',
    label: 'أبيض وأسود',
    steps: <FilterStep>[
      FilterStep(FilterOp.grayscale, 1),
      FilterStep(FilterOp.contrast, 1.08),
    ],
  ),
  CallLook(
    key: 'smooth1',
    label: 'تنعيم',
    steps: <FilterStep>[
      FilterStep(FilterOp.brightness, 1.05),
      FilterStep(FilterOp.saturate, 1.03),
    ],
    blurSigma: 2.4,
    smooth: 0.58,
  ),
  CallLook(
    key: 'smooth2',
    label: 'تنعيم قوي',
    steps: <FilterStep>[
      FilterStep(FilterOp.brightness, 1.07),
      FilterStep(FilterOp.saturate, 1.04),
    ],
    blurSigma: 4.2,
    smooth: 0.46,
  ),
];

/// The looks the call screen offers, which is five of the seven.
///
/// `تنعيم` and `تنعيم قوي` are measured, not doubted: at 720x1280 the plane path costs 33.7ms and
/// 40.9ms a frame against a 41.7ms budget on a server CPU, so a phone misses and the call stutters.
/// A look he can pick that halves his frame rate is worse than a look that is not offered, and he is
/// more likely to ask why two are missing than to enjoy a slideshow.
///
/// Their maths stays in [kCallLooks], tested, with no way in from the UI. The day there is a shader
/// path or a device measurement that says they hold, the work is done and only the door opens.
const List<String> kOfferedLookKeys = <String>['none', 'warm', 'cool', 'glow', 'bw'];

/// The looks a person can actually choose, in the site's order.
List<CallLook> get kOfferedLooks =>
    <CallLook>[for (final look in kCallLooks) if (kOfferedLookKeys.contains(look.key)) look];

/// The look for a key. An unknown or missing key is `بدون`, which is what the site does
/// (`setFilter` falls back to `none` when the key is not in its table).
CallLook lookByKey(String? key) {
  for (final look in kCallLooks) {
    if (look.key == key) return look;
  }
  return kCallLooks.first;
}

/// Applies a look to one RGBA frame and returns a new buffer. The input is not modified, because
/// the smooth looks need the sharp frame back.
///
/// `width` and `height` are the frame's own size; the blur needs them to find neighbours.
Uint8List applyCallLook(Uint8List rgba, int width, int height, CallLook look) {
  if (look.isNone) return Uint8List.fromList(rgba);
  final out = Uint8List.fromList(rgba);
  if (look.blurSigma > 0) _blurRgb(out, width, height, look.blurSigma);
  if (look.steps.isNotEmpty) _applySteps(out, look.steps);
  if (look.smooth > 0) {
    /* the sharp frame on top at the remainder, exactly as the site draws it */
    final kept = look.smooth;
    final sharp = 1 - look.smooth;
    for (var i = 0; i < out.length; i += 4) {
      out[i] = _byte(out[i] * kept + rgba[i] * sharp);
      out[i + 1] = _byte(out[i + 1] * kept + rgba[i + 1] * sharp);
      out[i + 2] = _byte(out[i + 2] * kept + rgba[i + 2] * sharp);
    }
  }
  return out;
}

/// The colour half alone, on one pixel given as 0..1 channels. Returns 0..1 channels.
///
/// Exposed because the maths is the part that has to match the site, and it is easier to check a
/// pixel than a frame.
List<double> applySteps(List<double> rgb, List<FilterStep> steps) {
  var r = rgb[0], g = rgb[1], b = rgb[2];
  for (final step in steps) {
    final m = _matrixOf(step);
    final nr = m[0] * r + m[1] * g + m[2] * b + m[9];
    final ng = m[3] * r + m[4] * g + m[5] * b + m[10];
    final nb = m[6] * r + m[7] * g + m[8] * b + m[11];
    r = _unit(nr);
    g = _unit(ng);
    b = _unit(nb);
  }
  return <double>[r, g, b];
}

void _applySteps(Uint8List rgba, List<FilterStep> steps) {
  final matrices = <List<double>>[for (final s in steps) _matrixOf(s)];
  for (var i = 0; i < rgba.length; i += 4) {
    var r = rgba[i] / 255, g = rgba[i + 1] / 255, b = rgba[i + 2] / 255;
    for (final m in matrices) {
      final nr = m[0] * r + m[1] * g + m[2] * b + m[9];
      final ng = m[3] * r + m[4] * g + m[5] * b + m[10];
      final nb = m[6] * r + m[7] * g + m[8] * b + m[11];
      r = _unit(nr);
      g = _unit(ng);
      b = _unit(nb);
    }
    rgba[i] = _byte(r * 255);
    rgba[i + 1] = _byte(g * 255);
    rgba[i + 2] = _byte(b * 255);
  }
}

/// A step as a 3x3 matrix in the first nine entries and a translation in the last three.
List<double> _matrixOf(FilterStep step) {
  const lum = <double>[0.2126, 0.7152, 0.0722];
  switch (step.op) {
    case FilterOp.saturate:
      final s = step.value;
      return <double>[
        0.213 + 0.787 * s, 0.715 - 0.715 * s, 0.072 - 0.072 * s,
        0.213 - 0.213 * s, 0.715 + 0.285 * s, 0.072 - 0.072 * s,
        0.213 - 0.213 * s, 0.715 - 0.715 * s, 0.072 + 0.928 * s,
        0, 0, 0,
      ];
    case FilterOp.sepia:
      const sepia = <double>[
        0.393, 0.769, 0.189, //
        0.349, 0.686, 0.168, //
        0.272, 0.534, 0.131,
      ];
      return _interpolateIdentity(sepia, step.value);
    case FilterOp.grayscale:
      return _interpolateIdentity(<double>[
        lum[0], lum[1], lum[2], //
        lum[0], lum[1], lum[2], //
        lum[0], lum[1], lum[2],
      ], step.value);
    case FilterOp.hueRotate:
      final c = math.cos(step.value * math.pi / 180);
      final s = math.sin(step.value * math.pi / 180);
      return <double>[
        0.213 + c * 0.787 - s * 0.213, 0.715 - c * 0.715 - s * 0.715, 0.072 - c * 0.072 + s * 0.928,
        0.213 - c * 0.213 + s * 0.143, 0.715 + c * 0.285 + s * 0.140, 0.072 - c * 0.072 - s * 0.283,
        0.213 - c * 0.213 - s * 0.787, 0.715 - c * 0.715 + s * 0.715, 0.072 + c * 0.928 + s * 0.072,
        0, 0, 0,
      ];
    case FilterOp.brightness:
      final b = step.value;
      return <double>[b, 0, 0, 0, b, 0, 0, 0, b, 0, 0, 0];
    case FilterOp.contrast:
      final k = step.value;
      final o = 0.5 * (1 - k);
      return <double>[k, 0, 0, 0, k, 0, 0, 0, k, o, o, o];
  }
}

/// `(1 - amount) * I + amount * matrix`, which is how the spec defines grayscale() and sepia().
List<double> _interpolateIdentity(List<double> matrix, double amount) {
  final out = List<double>.filled(12, 0);
  for (var i = 0; i < 9; i++) {
    final identity = (i % 4 == 0) ? 1.0 : 0.0;
    out[i] = (1 - amount) * identity + amount * matrix[i];
  }
  return out;
}

/// Separable Gaussian on the colour channels; alpha is left alone.
void _blurRgb(Uint8List rgba, int width, int height, double sigma) {
  final radius = (3 * sigma).ceil();
  final kernel = Float64List(radius * 2 + 1);
  var total = 0.0;
  for (var i = -radius; i <= radius; i++) {
    final v = math.exp(-(i * i) / (2 * sigma * sigma));
    kernel[i + radius] = v;
    total += v;
  }
  for (var i = 0; i < kernel.length; i++) {
    kernel[i] /= total;
  }

  final tmp = Uint8List(rgba.length);
  for (var y = 0; y < height; y++) {
    final row = y * width;
    for (var x = 0; x < width; x++) {
      for (var c = 0; c < 3; c++) {
        var sum = 0.0;
        for (var k = -radius; k <= radius; k++) {
          var sx = x + k;
          if (sx < 0) sx = 0;
          if (sx >= width) sx = width - 1;
          sum += kernel[k + radius] * rgba[(row + sx) * 4 + c];
        }
        tmp[(row + x) * 4 + c] = _byte(sum);
      }
      tmp[(row + x) * 4 + 3] = rgba[(row + x) * 4 + 3];
    }
  }

  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      for (var c = 0; c < 3; c++) {
        var sum = 0.0;
        for (var k = -radius; k <= radius; k++) {
          var sy = y + k;
          if (sy < 0) sy = 0;
          if (sy >= height) sy = height - 1;
          sum += kernel[k + radius] * tmp[(sy * width + x) * 4 + c];
        }
        rgba[(y * width + x) * 4 + c] = _byte(sum);
      }
    }
  }
}

double _unit(double v) => v <= 0 ? 0 : (v >= 1 ? 1 : v);

int _byte(double v) => v <= 0 ? 0 : (v >= 255 ? 255 : v.round());
