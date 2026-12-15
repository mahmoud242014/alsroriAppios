import 'dart:typed_data';

import 'package:agora_rtc_engine/agora_rtc_engine.dart';
import 'package:camera/camera.dart';

import 'call_filters.dart';
import 'call_filters_i420.dart';

/// Samples in one camera plane may be padded between rows or interleaved within a row.
class CallCameraPlane {
  const CallCameraPlane(this.bytes, this.rowStride, this.pixelStride);
  final Uint8List bytes;
  final int rowStride;
  final int pixelStride;
}

/// Copies the Android Y/U/V or Apple video-range Y/UV planes into tightly packed I420.
YuvFrame? packCallCameraPlanes(
  int width,
  int height,
  List<CallCameraPlane> planes, {
  required bool interleavedUv,
  bool mirrorInput = false,
}) {
  if (width <= 0 ||
      height <= 0 ||
      width.isOdd ||
      height.isOdd ||
      planes.length != (interleavedUv ? 2 : 3)) {
    return null;
  }
  final cw = width ~/ 2;
  final ch = height ~/ 2;
  bool fits(CallCameraPlane p, int w, int h, int offset) =>
      p.pixelStride > 0 &&
      (w - 1) * p.pixelStride + offset < p.rowStride &&
      (h - 1) * p.rowStride + (w - 1) * p.pixelStride + offset < p.bytes.length;
  if (!fits(planes[0], width, height, 0) ||
      !fits(planes[1], cw, ch, interleavedUv ? 1 : 0) ||
      (interleavedUv
          ? planes[1].pixelStride != 2
          : !fits(planes[2], cw, ch, 0))) {
    return null;
  }
  Uint8List copy(CallCameraPlane plane, int w, int h, [int offset = 0]) {
    final out = Uint8List(w * h);
    for (var y = 0; y < h; y++) {
      final start = y * plane.rowStride + offset;
      if (plane.pixelStride == 1 && !mirrorInput) {
        out.setRange(y * w, (y + 1) * w, plane.bytes, start);
      } else {
        for (var x = 0; x < w; x++) {
          final sourceX = mirrorInput ? w - 1 - x : x;
          out[y * w + x] = plane.bytes[start + sourceX * plane.pixelStride];
        }
      }
    }
    return out;
  }

  return YuvFrame(
    width: width,
    height: height,
    y: copy(planes[0], width, height),
    u: copy(planes[1], cw, ch),
    v: interleavedUv ? copy(planes[1], cw, ch, 1) : copy(planes[2], cw, ch),
  );
}

YuvFrame? packCallCameraImage(CameraImage image, {required bool front}) {
  if (image.format.group != ImageFormatGroup.yuv420) return null;
  // CoreVideo 420v is specifically UV interleaved, not Android NV21 (VU).
  final interleaved = image.format.raw == 875704438;
  if (!interleaved && image.format.raw != 35) return null;
  return packCallCameraPlanes(
      image.width,
      image.height,
      [
        for (var i = 0; i < image.planes.length; i++)
          CallCameraPlane(image.planes[i].bytes, image.planes[i].bytesPerRow,
              image.planes[i].bytesPerPixel ?? (interleaved && i == 1 ? 2 : 1)),
      ],
      interleavedUv: interleaved);
}

/// Builds the SDK buffer without mirroring the published picture. The caller supplies rotation and
/// Agora's monotonic clock; neither is guessed from the plane layout.
ExternalVideoFrame buildFilteredCallFrame(YuvFrame input, CallLook look,
    {required int timestampMs, required int rotation}) {
  final frame = look.isNone ? input : applyCallLookI420(input, look);
  final yEnd = frame.y.length;
  final uEnd = yEnd + frame.u.length;
  final bytes = Uint8List(uEnd + frame.v.length)
    ..setRange(0, yEnd, frame.y)
    ..setRange(yEnd, uEnd, frame.u)
    ..setRange(uEnd, uEnd + frame.v.length, frame.v);
  return ExternalVideoFrame(
    type: VideoBufferType.videoBufferRawData,
    format: VideoPixelFormat.videoPixelI420,
    buffer: bytes,
    stride: frame.width,
    height: frame.height,
    timestamp: timestampMs,
    rotation: rotation,
  );
}

/// Keeps at most one frame in flight. A slow SDK call drops frames rather than saving stale video
/// in a queue. Stop accepting frames before releasing the camera or destroying the SDK track.
class CallFilterFramePump {
  CallFilterFramePump(
      {required this.nowUs,
      required this.nextSdkTimestampMs,
      required this.push,
      this.intervalUs = 41667})
      : assert(intervalUs > 0);

  final int Function() nowUs;
  final Future<int> Function() nextSdkTimestampMs;
  final Future<void> Function(ExternalVideoFrame) push;
  final int intervalUs;
  int? _lastAcceptedUs;
  int? _lastTimestampMs;
  Future<void>? _inFlight;
  bool _closed = false;

  Future<bool> offer(YuvFrame? Function() capture, CallLook look,
      {required int rotation}) async {
    if (_closed || _inFlight != null) return false;
    final now = nowUs();
    final last = _lastAcceptedUs;
    if (last != null && now - last < intervalUs) return false;
    _lastAcceptedUs = now;
    // Own the bytes before the camera callback returns. The camera may reuse its buffer.
    final frame = capture();
    if (frame == null) return false;
    final completion = _send(frame, look, rotation);
    _inFlight = completion;
    try {
      await completion;
      return true;
    } finally {
      _inFlight = null;
    }
  }

  Future<void> _send(YuvFrame frame, CallLook look, int rotation) async {
    final ts = await nextSdkTimestampMs();
    if (ts < 0) throw StateError('Agora clock is unavailable');
    final last = _lastTimestampMs;
    final timestamp = last != null && ts <= last ? last + 1 : ts;
    _lastTimestampMs = timestamp;
    await push(buildFilteredCallFrame(frame, look,
        timestampMs: timestamp, rotation: rotation));
  }

  Future<void> close() async {
    _closed = true;
    final active = _inFlight;
    if (active == null) return;
    try {
      await active;
    } catch (_) {
      // The matching offer surfaces the error to the call owner. The drain still completes.
    }
  }
}
