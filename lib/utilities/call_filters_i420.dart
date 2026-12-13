/// The seven call looks, applied to the planes the camera already hands us.
///
/// The reference path in `call_filters.dart` works on RGBA and is the definition of each look, but
/// a measurement on a server CPU said what intuition said it would: at 720x1280 the full-resolution
/// RGBA path costs 50 to 68ms a frame for the colour looks and 367 to 519ms for the two smooth ones,
/// against a 41.7ms budget at 24fps. Converting YUV to RGB and back is most of that, and the blur at
/// full resolution is the rest.
///
/// So this path never leaves YUV. The colour steps are affine in RGB, the YUV to RGB conversion is
/// affine too, and the composition of two affine maps is one affine map: the whole look collapses to
/// a single 3x3 matrix and an offset in YUV space, computed once per look and then applied with
/// integer maths. The blur runs on luma only, at half resolution, because chroma blur at these radii
/// is invisible and the eye keeps its detail from luma.
///
/// One honest difference from a browser: composing the steps means the intermediate clamp after each
/// CSS function is not reproduced. Where the reference path clamps a highlight mid-sequence, this one
/// does not, so a few pixels at the extremes can differ by a couple of units. `call_filters_i420_test`
/// bounds that difference rather than claiming it away, and the RGBA path stays the definition.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'call_filters.dart';

/// One frame of YUV 4:2:0, as `camera`'s image stream and Agora's I420 frames both give it: full
/// resolution luma, half resolution chroma in each direction.
class YuvFrame {
  YuvFrame({
    required this.y,
    required this.u,
    required this.v,
    required this.width,
    required this.height,
  });

  final Uint8List y;
  final Uint8List u;
  final Uint8List v;
  final int width;
  final int height;

  int get chromaWidth => (width + 1) ~/ 2;
  int get chromaHeight => (height + 1) ~/ 2;

  YuvFrame copy() => YuvFrame(
        y: Uint8List.fromList(y),
        u: Uint8List.fromList(u),
        v: Uint8List.fromList(v),
        width: width,
        height: height,
      );
}

/// The look as one affine map in YUV space, in fixed point.
///
/// `m` is a 3x3 matrix and `o` an offset, both scaled by [_one]; a plane value `p` becomes
/// `(m * p + o) >> _shift`.
class _YuvLook {
  const _YuvLook(this.m, this.o, this.blurSigma, this.smooth);

  final List<int> m;
  final List<int> o;
  final double blurSigma;
  final double smooth;

  bool get isIdentity => smooth == 0 && blurSigma == 0 && _isIdentityMatrix;

  bool get _isIdentityMatrix {
    const identity = <int>[_one, 0, 0, 0, _one, 0, 0, 0, _one];
    for (var i = 0; i < 9; i++) {
      if (m[i] != identity[i]) return false;
    }
    for (var i = 0; i < 3; i++) {
      if (o[i] != 0) return false;
    }
    return true;
  }
}

const int _shift = 12;
const int _one = 1 << _shift;

/// BT.601 limited range, the conversion an Android camera's YUV planes carry.
const List<double> _rgbFromYuv = <double>[
  1.164, 0.000, 1.596, //
  1.164, -0.392, -0.813, //
  1.164, 2.017, 0.000,
];
const List<double> _rgbOffset = <double>[-1.164 * 16 - 1.596 * 128, -1.164 * 16 + 0.392 * 128 + 0.813 * 128, -1.164 * 16 - 2.017 * 128];
const List<double> _yuvFromRgb = <double>[
  65.481 / 255, 128.553 / 255, 24.966 / 255, //
  -37.797 / 255, -74.203 / 255, 112.0 / 255, //
  112.0 / 255, -93.786 / 255, -18.214 / 255,
];
const List<double> _yuvOffset = <double>[16, 128, 128];

/// The colour steps of a look, composed into one affine map in 0..1 RGB, in the site's order.
///
/// Each step is itself affine (`contrast` carries an offset, the others do not), so the product is
/// exact: `M = Mn * ... * M1` and `o = Mn * ... * M2 * o1 + ... + on`.
List<double> composeColorSteps(List<FilterStep> steps) {
  var m = <double>[1, 0, 0, 0, 1, 0, 0, 0, 1];
  var o = <double>[0, 0, 0];
  for (final step in steps) {
    final s = _stepMatrix(step);
    final next = List<double>.filled(9, 0);
    for (var r = 0; r < 3; r++) {
      for (var c = 0; c < 3; c++) {
        next[r * 3 + c] = s[r * 3] * m[c] + s[r * 3 + 1] * m[3 + c] + s[r * 3 + 2] * m[6 + c];
      }
    }
    final nextO = <double>[
      for (var r = 0; r < 3; r++) s[r * 3] * o[0] + s[r * 3 + 1] * o[1] + s[r * 3 + 2] * o[2] + s[9 + r],
    ];
    m = next;
    o = nextO;
  }
  return <double>[...m, ...o];
}

/// The same map, expressed on Y, U and V.
List<double> composeColorStepsYuv(List<FilterStep> steps) {
  final rgb = composeColorSteps(steps);
  /* rgb_out = M * (A * yuv + b) + o  =  (M A) yuv + (M b + o); then yuv_out = Ainv (rgb_out - b_inv) */
  final ma = List<double>.filled(9, 0);
  for (var r = 0; r < 3; r++) {
    for (var c = 0; c < 3; c++) {
      ma[r * 3 + c] = rgb[r * 3] * _rgbFromYuv[c] +
          rgb[r * 3 + 1] * _rgbFromYuv[3 + c] +
          rgb[r * 3 + 2] * _rgbFromYuv[6 + c];
    }
  }
  /* the CSS steps carry their offset in 0..1 units, this matrix works in 0..255, so it scales */
  final mb = <double>[
    for (var r = 0; r < 3; r++)
      rgb[r * 3] * _rgbOffset[0] + rgb[r * 3 + 1] * _rgbOffset[1] + rgb[r * 3 + 2] * _rgbOffset[2] + 255 * rgb[9 + r],
  ];
  final out = List<double>.filled(9, 0);
  for (var r = 0; r < 3; r++) {
    for (var c = 0; c < 3; c++) {
      out[r * 3 + c] = _yuvFromRgb[r * 3] * ma[c] +
          _yuvFromRgb[r * 3 + 1] * ma[3 + c] +
          _yuvFromRgb[r * 3 + 2] * ma[6 + c];
    }
  }
  /* yuv_out = Ainv * rgb_out + binv, and rgb_out already carries everything but binv */
  final outO = <double>[
    for (var r = 0; r < 3; r++)
      _yuvFromRgb[r * 3] * mb[0] +
          _yuvFromRgb[r * 3 + 1] * mb[1] +
          _yuvFromRgb[r * 3 + 2] * mb[2] +
          _yuvOffset[r],
  ];
  return <double>[...out, ...outO];
}

_YuvLook _lookFor(CallLook look) {
  final yuv = composeColorStepsYuv(look.steps);
  return _YuvLook(
    <int>[for (var i = 0; i < 9; i++) (yuv[i] * _one).round()],
    <int>[for (var i = 9; i < 12; i++) (yuv[i] * _one).round()],
    look.blurSigma,
    look.smooth,
  );
}

/// Applies a look to a frame and returns new planes; the input is left alone, because the smooth
/// looks need the sharp frame back for the overlay.
YuvFrame applyCallLookI420(YuvFrame frame, CallLook look) {
  if (look.isNone) return frame.copy();
  final applied = _lookFor(look);
  final w = frame.width;
  final h = frame.height;
  final cw = frame.chromaWidth;
  final ch = frame.chromaHeight;

  final out = YuvFrame(
    y: Uint8List(frame.y.length),
    u: Uint8List(frame.u.length),
    v: Uint8List(frame.v.length),
    width: w,
    height: h,
  );

  /* the blur, when the look has one, runs on a half resolution copy of luma and is stretched back */
  final blurredY = applied.blurSigma > 0 ? _blurLumaHalf(frame, applied.blurSigma) : frame.y;

  final m = applied.m;
  final o = applied.o;
  final kept = applied.smooth;
  final sharp = applied.smooth > 0 ? 1 - applied.smooth : 0;

  for (var row = 0; row < h; row++) {
    final cRow = (row >> 1) * cw;
    for (var col = 0; col < w; col++) {
      final i = row * w + col;
      final ci = cRow + (col >> 1);
      final yIn = blurredY[i];
      final uIn = frame.u[ci];
      final vIn = frame.v[ci];

      var yOut = (m[0] * yIn + m[1] * uIn + m[2] * vIn + o[0]) >> _shift;
      if (yOut < 16) {
        yOut = 16;
      } else if (yOut > 235) {
        yOut = 235;
      }
      if (kept > 0) {
        final ySharp = (m[0] * frame.y[i] + m[1] * uIn + m[2] * vIn + o[0]) >> _shift;
        yOut = (kept * yOut + sharp * (ySharp < 16 ? 16 : (ySharp > 235 ? 235 : ySharp))).round();
        if (yOut < 16) {
          yOut = 16;
        } else if (yOut > 235) {
          yOut = 235;
        }
      }
      out.y[i] = yOut;
    }
  }

  for (var row = 0; row < ch; row++) {
    for (var col = 0; col < cw; col++) {
      final ci = row * cw + col;
      final yIn = blurredY[(row * 2) * w + (col * 2)];
      final uIn = frame.u[ci];
      final vIn = frame.v[ci];
      var uOut = (m[3] * yIn + m[4] * uIn + m[5] * vIn + o[1]) >> _shift;
      var vOut = (m[6] * yIn + m[7] * uIn + m[8] * vIn + o[2]) >> _shift;
      if (kept > 0) {
        final uSharp = (m[3] * frame.y[(row * 2) * w + (col * 2)] + m[4] * uIn + m[5] * vIn + o[1]) >> _shift;
        final vSharp = (m[6] * frame.y[(row * 2) * w + (col * 2)] + m[7] * uIn + m[8] * vIn + o[2]) >> _shift;
        uOut = (kept * uOut + sharp * uSharp).round();
        vOut = (kept * vOut + sharp * vSharp).round();
      }
      out.u[ci] = uOut < 16 ? 16 : (uOut > 240 ? 240 : uOut);
      out.v[ci] = vOut < 16 ? 16 : (vOut > 240 ? 240 : vOut);
    }
  }
  return out;
}

/// Half resolution luma, a separable blur with integer weights, stretched back to full size.
///
/// Stretching with the nearest neighbour is deliberate: this plane is already a blur, and the sharp
/// frame is laid back over it at 42% or 54%, so the blocks are a fraction of an already soft image.
Uint8List _blurLumaHalf(YuvFrame frame, double sigma) {
  final w = frame.width;
  final h = frame.height;
  final hw = (w + 1) ~/ 2;
  final hh = (h + 1) ~/ 2;

  final small = Uint8List(hw * hh);
  for (var row = 0; row < hh; row++) {
    for (var col = 0; col < hw; col++) {
      var sum = 0;
      var n = 0;
      for (var dy = 0; dy < 2; dy++) {
        final sy = row * 2 + dy;
        if (sy >= h) continue;
        for (var dx = 0; dx < 2; dx++) {
          final sx = col * 2 + dx;
          if (sx >= w) continue;
          sum += frame.y[sy * w + sx];
          n++;
        }
      }
      small[row * hw + col] = n == 0 ? 16 : sum ~/ n;
    }
  }

  final halfSigma = sigma / 2;
  final radius = (3 * halfSigma).ceil();
  final kernel = List<int>.filled(radius * 2 + 1, 0);
  final weights = List<double>.filled(radius * 2 + 1, 0);
  for (var i = -radius; i <= radius; i++) {
    weights[i + radius] = math.exp(-(i * i) / (2 * halfSigma * halfSigma));
  }
  var sumW = 0.0;
  for (final v in weights) {
    sumW += v;
  }
  for (var i = 0; i < kernel.length; i++) {
    kernel[i] = (weights[i] / sumW * 1024).round();
  }

  final tmp = Uint8List(hw * hh);
  for (var row = 0; row < hh; row++) {
    for (var col = 0; col < hw; col++) {
      var acc = 0;
      for (var k = -radius; k <= radius; k++) {
        var sx = col + k;
        if (sx < 0) sx = 0;
        if (sx >= hw) sx = hw - 1;
        acc += kernel[k + radius] * small[row * hw + sx];
      }
      tmp[row * hw + col] = (acc >> 10).clamp(0, 255);
    }
  }
  final out = Uint8List(w * h);
  for (var row = 0; row < h; row++) {
    for (var col = 0; col < w; col++) {
      var acc = 0;
      for (var k = -radius; k <= radius; k++) {
        var sy = (row >> 1) + k;
        if (sy < 0) sy = 0;
        if (sy >= hh) sy = hh - 1;
        acc += kernel[k + radius] * tmp[sy * hw + (col >> 1)];
      }
      out[row * w + col] = (acc >> 10).clamp(0, 255);
    }
  }
  return out;
}

/// The 3x3 matrix and offset of one CSS filter function, in 0..1 RGB. The same values as
/// `call_filters.dart`; kept here as numbers so the composition has no matrix to import.
List<double> _stepMatrix(FilterStep step) {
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
      const sepia = <double>[0.393, 0.769, 0.189, 0.349, 0.686, 0.168, 0.272, 0.534, 0.131];
      return _mix(sepia, step.value);
    case FilterOp.grayscale:
      return _mix(<double>[lum[0], lum[1], lum[2], lum[0], lum[1], lum[2], lum[0], lum[1], lum[2]], step.value);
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
      final off = 0.5 * (1 - k);
      return <double>[k, 0, 0, 0, k, 0, 0, 0, k, off, off, off];
  }
}

List<double> _mix(List<double> matrix, double amount) {
  final out = List<double>.filled(12, 0);
  for (var i = 0; i < 9; i++) {
    final identity = (i % 4 == 0) ? 1.0 : 0.0;
    out[i] = (1 - amount) * identity + amount * matrix[i];
  }
  return out;
}
