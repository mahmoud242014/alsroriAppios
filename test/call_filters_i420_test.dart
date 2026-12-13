import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/call_filters.dart';
import 'package:alsrori_app/utilities/call_filters_i420.dart';

/// The plane path has to give the same picture as the reference path, or the measurement that made
/// it worth writing is worthless. These tests hold it to the reference within a few units: the
/// chroma planes are a quarter of the size and the range is limited, so a couple of units are the
/// cost of never converting to RGB, not a mistake.
List<int> _rgbToYuv(List<int> rgb) {
  final r = rgb[0], g = rgb[1], b = rgb[2];
  return <int>[
    (16 + (65.481 * r + 128.553 * g + 24.966 * b) / 255).round().clamp(16, 235),
    (128 + (-37.797 * r - 74.203 * g + 112.0 * b) / 255).round().clamp(16, 240),
    (128 + (112.0 * r - 93.786 * g - 18.214 * b) / 255).round().clamp(16, 240),
  ];
}

List<int> _yuvToRgb(int y, int u, int v) {
  return <int>[
    (1.164 * (y - 16) + 1.596 * (v - 128)).round().clamp(0, 255),
    (1.164 * (y - 16) - 0.392 * (u - 128) - 0.813 * (v - 128)).round().clamp(0, 255),
    (1.164 * (y - 16) + 2.017 * (u - 128)).round().clamp(0, 255),
  ];
}

YuvFrame _flat(List<int> rgb, {int width = 8, int height = 8}) {
  final yuv = _rgbToYuv(rgb);
  final cw = (width + 1) ~/ 2;
  final ch = (height + 1) ~/ 2;
  return YuvFrame(
    y: Uint8List(width * height)..fillRange(0, width * height, yuv[0]),
    u: Uint8List(cw * ch)..fillRange(0, cw * ch, yuv[1]),
    v: Uint8List(cw * ch)..fillRange(0, cw * ch, yuv[2]),
    width: width,
    height: height,
  );
}

List<int> _centre(YuvFrame frame) {
  final x = frame.width ~/ 2;
  final y = frame.height ~/ 2;
  final cw = frame.chromaWidth;
  return _yuvToRgb(
    frame.y[y * frame.width + x],
    frame.u[(y ~/ 2) * cw + (x ~/ 2)],
    frame.v[(y ~/ 2) * cw + (x ~/ 2)],
  );
}

void main() {
  test('بدون gives the planes back unchanged', () {
    final frame = _flat(<int>[200, 100, 50]);
    final out = applyCallLookI420(frame, lookByKey('none'));
    expect(out.y, equals(frame.y));
    expect(out.u, equals(frame.u));
    expect(out.v, equals(frame.v));
    expect(identical(out.y, frame.y), isFalse, reason: 'the caller keeps its own planes');
  });

  test('the composed matrix is the same maths as the reference path', () {
    /* only colours that never leave 0..1 on their way through the steps: the composition has no
       clamp in the middle, and that difference is pinned in its own test below */
    final colours = <List<int>>[
      <int>[200, 100, 50],
      <int>[128, 128, 128],
    ];
    for (final look in kCallLooks) {
      if (look.steps.isEmpty) continue;
      final composed = composeColorSteps(look.steps);
      for (final rgb in colours) {
        final expected = applySteps(<double>[rgb[0] / 255, rgb[1] / 255, rgb[2] / 255], look.steps);
        final actual = <double>[
          for (var r = 0; r < 3; r++)
            (composed[r * 3] * rgb[0] + composed[r * 3 + 1] * rgb[1] + composed[r * 3 + 2] * rgb[2]) / 255 +
                composed[9 + r],
        ];
        for (var c = 0; c < 3; c++) {
          expect(actual[c], closeTo(expected[c], 1e-9),
              reason: '${look.key} on $rgb channel $c');
        }
      }
    }
  });

  test('a highlight that the CSS clamps mid-sequence is documented, not hidden', () {
    /* إشراق on white: brightness(1.14) saturates at 1, then contrast(.94) pulls it to .97, so a
       browser ends at 247. The composed path keeps going and would land above 1. The plane path
       clamps on the Y plane, so what the far end gets is the top of the range. That is the cost of
       one matrix instead of four steps, and it is written down rather than papered over. */
    final reference = applyCallLook(Uint8List.fromList(<int>[255, 255, 255, 255]), 1, 1, lookByKey('glow'));
    expect(reference[0], 247);
    final composed = composeColorSteps(lookByKey('glow').steps);
    final white = (composed[0] + composed[1] + composed[2]) * 255 + composed[9];
    expect(white, greaterThan(255), reason: 'the composed path does not clamp in the middle');
  });

  test('the colour looks land within a few units of the reference path', () {
    for (final key in <String>['bw', 'warm', 'cool', 'glow']) {
      for (final rgb in <List<int>>[
        <int>[200, 100, 50],
        <int>[128, 128, 128],
        <int>[180, 140, 120],
      ]) {
        final reference = applyCallLook(
          Uint8List.fromList(<int>[rgb[0], rgb[1], rgb[2], 255]),
          1,
          1,
          lookByKey(key),
        );
        final plane = _centre(applyCallLookI420(_flat(rgb), lookByKey(key)));
        for (var c = 0; c < 3; c++) {
          expect(plane[c], closeTo(reference[c], 6),
              reason: '$key on $rgb channel $c: planes $plane, reference '
                  '${<int>[reference[0], reference[1], reference[2]]}');
        }
      }
    }
  });

  test('the smooth looks land within a few units of the reference path', () {
    for (final key in <String>['smooth1', 'smooth2']) {
      for (final rgb in <List<int>>[
        <int>[200, 100, 50],
        <int>[240, 200, 180],
      ]) {
        final reference = applyCallLook(
          Uint8List.fromList(<int>[rgb[0], rgb[1], rgb[2], 255]),
          1,
          1,
          lookByKey(key),
        );
        final plane = _centre(applyCallLookI420(_flat(rgb), lookByKey(key)));
        for (var c = 0; c < 3; c++) {
          expect(plane[c], closeTo(reference[c], 8),
              reason: '$key on $rgb channel $c: planes $plane');
        }
      }
    }
  });

  test('the smooth composite keeps the site\'s 58/42 in the luma plane', () {
    final look = lookByKey('smooth1');
    final rgb = <int>[200, 100, 50];
    final frame = _flat(rgb);
    final composed = composeColorStepsYuv(look.steps);
    final yIn = frame.y[0];
    final uIn = frame.u[0];
    final vIn = frame.v[0];
    final filtered =
        (composed[0] * yIn + composed[1] * uIn + composed[2] * vIn + composed[9]).round().clamp(16, 235);
    final out = applyCallLookI420(frame, look);
    final expected = (0.58 * filtered + 0.42 * yIn).round();
    expect(out.y[0], closeTo(expected, 2),
        reason: 'the filtered frame at 58% with the sharp frame at 42%, in the luma plane');
  });

  test('a red frame stays red', () {
    final out = _centre(applyCallLookI420(_flat(<int>[220, 40, 40]), lookByKey('warm')));
    expect(out[0], greaterThan(out[1]));
    expect(out[0], greaterThan(out[2]));
  });

  test('the input frame is not modified', () {
    final frame = _flat(<int>[120, 160, 200]);
    final before = <int>[frame.y[0], frame.u[0], frame.v[0]];
    applyCallLookI420(frame, lookByKey('smooth2'));
    expect(<int>[frame.y[0], frame.u[0], frame.v[0]], equals(before));
  });
}
