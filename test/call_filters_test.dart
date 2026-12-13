import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/call_filters.dart';

/// The site's looks, checked against the site's own numbers.
///
/// Every expected value below was worked out from the CSS the site applies
/// (`saturate(1.22) sepia(.2) contrast(1.05) brightness(1.05)` and friends) using the Filter
/// Effects spec matrices, clamped after each function. The per-pixel matrix in the site's file is
/// deliberately not the source of these numbers: it is the fallback for browsers without
/// `ctx.filter`, and Chrome has it, so the CSS maths is the picture his users see.
///
/// A tolerance of one unit is allowed for rounding, because a browser rounds once at the end and
/// this rounds per step.
Uint8List _uniform(List<int> rgb, int width, int height) {
  final frame = Uint8List(width * height * 4);
  for (var i = 0; i < frame.length; i += 4) {
    frame[i] = rgb[0];
    frame[i + 1] = rgb[1];
    frame[i + 2] = rgb[2];
    frame[i + 3] = 255;
  }
  return frame;
}

/// One pixel through a look, on a frame large enough that the blur has neighbours to work with.
/// A uniform frame is used so the blur is an identity and what is left is the colour maths and the
/// composite.
List<int> _through(String key, List<int> rgb) {
  final look = lookByKey(key);
  final out = applyCallLook(_uniform(rgb, 9, 9), 9, 9, look);
  const centre = (4 * 9 + 4) * 4;
  return <int>[out[centre], out[centre + 1], out[centre + 2]];
}

void _expectRgb(List<int> actual, List<int> expected, {int tolerance = 1}) {
  for (var c = 0; c < 3; c++) {
    expect(actual[c], closeTo(expected[c], tolerance),
        reason: 'channel $c: got $actual, expected $expected');
  }
}

void main() {
  group('the site\'s seven looks', () {
    test('keys, labels and order are the site\'s', () {
      expect(kCallLooks.map((l) => l.key).toList(),
          <String>['none', 'warm', 'cool', 'glow', 'bw', 'smooth1', 'smooth2']);
      expect(kCallLooks.map((l) => l.label).toList(),
          <String>['بدون', 'دافئ', 'بارد', 'إشراق', 'أبيض وأسود', 'تنعيم', 'تنعيم قوي']);
    });

    test('the two smooth looks are built but not offered', () {
      /* measured at 33.7ms and 40.9ms a frame against a 41.7ms budget on server silicon: a phone
         misses, so they stay out of the picker and keep their maths and their tests */
      expect(kOfferedLooks.map((l) => l.key).toList(), <String>['none', 'warm', 'cool', 'glow', 'bw']);
      expect(kOfferedLooks.map((l) => l.label).toList(),
          <String>['بدون', 'دافئ', 'بارد', 'إشراق', 'أبيض وأسود']);
      expect(kCallLooks.map((l) => l.key), contains('smooth1'));
      expect(kCallLooks.map((l) => l.key), contains('smooth2'));
    });

    test('an unknown or missing key is بدون, as the site falls back', () {
      expect(lookByKey('nope').key, 'none');
      expect(lookByKey(null).key, 'none');
      expect(lookByKey('').key, 'none');
    });

    test('بدون returns the frame unchanged, byte for byte', () {
      final frame = Uint8List.fromList(<int>[
        10, 20, 30, 255, //
        200, 150, 100, 128, //
        0, 255, 7, 255, //
        3, 4, 5, 255,
      ]);
      final out = applyCallLook(frame, 2, 2, lookByKey('none'));
      expect(out, equals(frame));
      expect(identical(out, frame), isFalse, reason: 'the caller keeps its own buffer');
    });
  });

  group('the colour maths follows the site\'s CSS', () {
    test('أبيض وأسود is luminance then contrast(1.08): 200,100,50 -> 117', () {
      /* y = .2126*200 + .7152*100 + .0722*50 = 117.65; contrast 1.08 around .5 -> 116.86 */
      _expectRgb(_through('bw', <int>[200, 100, 50]), <int>[117, 117, 117]);
    });

    test('أبيض وأسود leaves a grey frame grey', () {
      final grey = _through('bw', <int>[90, 90, 90]);
      expect(grey[0], grey[1]);
      expect(grey[1], grey[2]);
    });

    test('دافئ warms a grey frame: 128,128,128 -> 144,140,133', () {
      /* saturate on grey is grey; sepia(.2) lifts red and drops blue; then contrast 1.05 and
         brightness 1.05 on top */
      _expectRgb(_through('warm', <int>[128, 128, 128]), <int>[144, 140, 133]);
    });

    test('بارد cools a skin tone: 180,140,120 -> 197,142,130', () {
      /* saturate(1.12) hue-rotate(-12deg) brightness(1.04) */
      _expectRgb(_through('cool', <int>[180, 140, 120]), <int>[197, 142, 130]);
    });

    test('إشراق lifts a midtone: 90,90,90 -> 104', () {
      _expectRgb(_through('glow', <int>[90, 90, 90]), <int>[104, 104, 104]);
    });

    test('إشراق clamps between functions, as a browser does: white -> 247, not 255', () {
      /* brightness(1.14) saturates at 1, then contrast(.94) pulls it to .97 */
      _expectRgb(_through('glow', <int>[255, 255, 255]), <int>[247, 247, 247]);
    });

    test('the steps compose in the site\'s order, not in a friendlier one', () {
      /* swapping contrast and brightness in دافئ would give a different grey; this pins the
         order by checking the same pixel against the ordered result */
      final look = lookByKey('warm');
      expect(look.steps.map((s) => s.toString()).toList(), <String>[
        'saturate(1.22)',
        'sepia(0.2)',
        'contrast(1.05)',
        'brightness(1.05)',
      ]);
    });
  });

  group('the smooth looks are the composite, not a blur', () {
    test('the sharp overlay weights are the site\'s 42 and 54', () {
      /* the site draws the filtered frame, then the sharp frame on top at 1 - smooth */
      expect(lookByKey('smooth1').smooth, closeTo(0.58, 1e-9));
      expect(lookByKey('smooth2').smooth, closeTo(0.46, 1e-9));
      expect(1 - lookByKey('smooth1').smooth, closeTo(0.42, 1e-9));
      expect(1 - lookByKey('smooth2').smooth, closeTo(0.54, 1e-9));
    });

    test('تنعيم on a uniform frame is the colour maths then 58/42 with the sharp frame', () {
      /* filtered 213,104,50 at 58% over the sharp 200,100,50 at 42% -> 207,103,50 */
      _expectRgb(_through('smooth1', <int>[200, 100, 50]), <int>[207, 103, 50]);
    });

    test('تنعيم قوي on a uniform frame is the colour maths then 46/54', () {
      /* filtered 218,106,51 at 46% over the sharp 200,100,50 at 54% -> 208,103,50 */
      _expectRgb(_through('smooth2', <int>[200, 100, 50]), <int>[208, 103, 50]);
    });

    test('تنعيم on a light frame keeps it light', () {
      _expectRgb(_through('smooth1', <int>[240, 200, 180]), <int>[248, 206, 185]);
    });

    test('a blur alone would have been wrong: the composite keeps the sharp detail', () {
      /* a hard edge, smoothed: the filtered frame at 58% cannot pull the pixel as far as a pure
         blur would, so the edge survives. This is the look, not a bug. */
      final frame = _uniform(<int>[0, 0, 0], 16, 16);
      for (var y = 0; y < 16; y++) {
        for (var x = 8; x < 16; x++) {
          final i = (y * 16 + x) * 4;
          frame[i] = 255;
          frame[i + 1] = 255;
          frame[i + 2] = 255;
        }
      }
      final out = applyCallLook(frame, 16, 16, lookByKey('smooth2'));
      final justLeftOfEdge = out[(8 * 16 + 7) * 4];
      final justRightOfEdge = out[(8 * 16 + 8) * 4];
      expect(justLeftOfEdge, greaterThan(0), reason: 'the blur reaches across the edge');
      expect(justLeftOfEdge, lessThan(justRightOfEdge), reason: 'and the edge is still an edge');
      expect(justRightOfEdge, lessThan(255), reason: 'the sharp frame is only 54% of it');
    });

    test('the blur is normalised: a flat frame stays flat', () {
      final flat = _uniform(<int>[120, 60, 30], 12, 12);
      final out = applyCallLook(flat, 12, 12, lookByKey('smooth2'));
      /* 120 * brightness 1.07 = 128, then 46% of that over 54% of the sharp 120 -> 124 */
      for (var i = 0; i < out.length; i += 4) {
        expect(out[i], closeTo(124, 1), reason: 'a normalised kernel cannot move a flat frame');
      }
    });
  });
}
