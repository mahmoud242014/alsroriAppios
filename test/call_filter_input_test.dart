import 'dart:async';
import 'dart:typed_data';

import 'package:agora_rtc_engine/agora_rtc_engine.dart';
import 'package:alsrori_app/utilities/call_filter_input.dart';
import 'package:alsrori_app/utilities/call_filters.dart';
import 'package:alsrori_app/utilities/call_filters_i420.dart';
import 'package:flutter_test/flutter_test.dart';

CallCameraPlane _plane(List<int> values, int row, [int pixel = 1]) =>
    CallCameraPlane(Uint8List.fromList(values), row, pixel);
final _y = _plane([34, 66, 89, 132, 255, 45, 53, 89, 235, 255], 5);

void main() {
  test('padded Android planes and iOS interleaved UV pack identically', () {
    final android = packCallCameraPlanes(
        4,
        2,
        [
          _y,
          _plane([90, 255, 130], 4, 2),
          _plane([180, 255, 110], 4, 2),
        ],
        interleavedUv: false)!;
    final ios = packCallCameraPlanes(
        4,
        2,
        [
          _y,
          _plane([90, 180, 130, 110, 255, 255], 6, 2),
        ],
        interleavedUv: true)!;
    expect(android.y, [34, 66, 89, 132, 45, 53, 89, 235]);
    expect(android.u, [90, 130]);
    expect(android.v, [180, 110]);
    expect(ios.y, android.y);
    expect(ios.u, android.u);
    expect(ios.v, android.v);
  });

  test('short planes and odd frame sizes are rejected, not sent to the SDK',
      () {
    expect(
        packCallCameraPlanes(
            4,
            2,
            [
              _y,
              _plane([90, 180, 130], 4, 2)
            ],
            interleavedUv: true),
        isNull);
    expect(
        packCallCameraPlanes(
            3,
            2,
            [
              _y,
              _plane([90, 180, 130, 110], 4, 2)
            ],
            interleavedUv: true),
        isNull);
  });

  test(
      'every offered look generates the exact Dart I420 reference in SDK byte order',
      () {
    final frame = packCallCameraPlanes(
        4,
        2,
        [
          _y,
          _plane([90, 180, 130, 110], 4, 2),
        ],
        interleavedUv: true)!;
    for (final look in kOfferedLooks) {
      final expected = applyCallLookI420(frame, look);
      final sdk =
          buildFilteredCallFrame(frame, look, timestampMs: 12345, rotation: 90);
      expect(sdk.buffer, [...expected.y, ...expected.u, ...expected.v],
          reason: look.key);
      expect(sdk.stride, 4);
      expect(sdk.height, 2);
      expect(sdk.format, VideoPixelFormat.videoPixelI420);
      expect(sdk.timestamp, 12345);
      expect(sdk.rotation, 90);
    }
  });
  test('frame pump drops backlog and stops accepting before teardown drains',
      () async {
    final frame = packCallCameraPlanes(
        4,
        2,
        [
          _y,
          _plane([90, 180, 130, 110], 4, 2),
        ],
        interleavedUv: true)!;
    var now = 0;
    final pushed = <int>[];
    final block = Completer<void>();
    final pump = CallFilterFramePump(
        nowUs: () => now,
        nextSdkTimestampMs: () async => 500,
        push: (value) async {
          pushed.add(value.timestamp!);
          await block.future;
        });
    final look = kOfferedLooks.first;
    final inFlight = pump.offer(() => frame, look, rotation: 0);
    now = 50000;
    expect(
        await pump.offer(() => throw StateError('backlog'), look, rotation: 0),
        isFalse);
    var drained = false;
    final closing = pump.close().then((_) => drained = true);
    await Future<void>.value();
    expect(drained, isFalse);
    expect(
        await pump.offer(() => throw StateError('closed'), look, rotation: 0),
        isFalse);
    block.complete();
    expect(await inFlight, isTrue);
    await closing;
    expect(drained, isTrue);
    expect(pushed, [500]);
  });
  test(
      'front iOS input is unmirrored in luma and both chroma planes before publish',
      () {
    final frame = packCallCameraPlanes(
        4,
        2,
        [
          _y,
          _plane([90, 180, 130, 110], 4, 2)
        ],
        interleavedUv: true,
        mirrorInput: true)!;
    expect(frame.y, [132, 89, 66, 34, 235, 89, 53, 45]);
    expect(frame.u, [130, 90]);
    expect(frame.v, [110, 180]);
  });
}
