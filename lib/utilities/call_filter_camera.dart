import 'dart:async';

import 'package:agora_rtc_engine/agora_rtc_engine.dart';
import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'call_filter_input.dart';
import 'call_filters.dart';

/// Experimental mobile camera. Only the opt-in call engine uses it; live keeps its existing camera.
class CallFilterCamera {
  CallFilterCamera(this.engine, this.track);
  final RtcEngine engine;
  final int track;
  final ready = ValueNotifier<bool>(false);
  final _clock = Stopwatch()..start();
  CameraController? _camera;
  CallFilterFramePump? _pump;
  CallLook look = lookByKey('none');
  List<CameraDescription> _cameras = const [];
  int _index = 0;
  bool get front =>
      _cameras.isEmpty ||
      _cameras[_index].lensDirection == CameraLensDirection.front;

  Future<void> start() async {
    if (_camera != null) return;
    if (_cameras.isEmpty) {
      _cameras = (await availableCameras())
          .where((d) =>
              d.lensDirection == CameraLensDirection.front ||
              d.lensDirection == CameraLensDirection.back)
          .toList();
      if (_cameras.isEmpty) throw StateError('No camera is available');
      final frontIndex = _cameras
          .indexWhere((d) => d.lensDirection == CameraLensDirection.front);
      _index = frontIndex < 0 ? 0 : frontIndex;
    }
    final description = _cameras[_index];
    final controller = CameraController(description, ResolutionPreset.medium,
        fps: 24, enableAudio: false, imageFormatGroup: ImageFormatGroup.yuv420);
    final pump = CallFilterFramePump(
      nowUs: () => _clock.elapsedMicroseconds,
      nextSdkTimestampMs: engine.getCurrentMonotonicTimeInMs,
      push: (frame) => engine
          .getMediaEngine()
          .pushVideoFrame(frame: frame, videoTrackId: track),
    );
    _camera = controller;
    _pump = pump;
    try {
      await controller.initialize();
      var logged = false;
      await controller.startImageStream((image) {
        unawaited(pump
            .offer(
                () => packCallCameraImage(image,
                    front:
                        description.lensDirection == CameraLensDirection.front),
                look,
                rotation: callFrameRotation(
                    description, controller.value.deviceOrientation))
            .then<void>((pushed) {
          if (pushed && identical(_pump, pump)) ready.value = true;
        }, onError: (Object error, StackTrace trace) {
          if (logged) return;
          logged = true;
          debugPrint('call: external video push failed (${error.runtimeType})');
        }));
      });
    } catch (_) {
      await stop();
      rethrow;
    }
  }

  Future<void> flip() async {
    if (_cameras.length < 2 || _camera == null) return;
    final direction = _cameras[_index].lensDirection;
    final next = _cameras.indexWhere((d) => d.lensDirection != direction);
    if (next < 0) return;
    await stop();
    _index = next;
    await start();
  }

  Future<void> stop() async {
    final camera = _camera;
    final pump = _pump;
    _camera = null;
    _pump = null;
    ready.value = false;
    // Close acceptance synchronously, then drain before releasing the camera.
    final drain = pump?.close();
    try {
      if (camera != null && camera.value.isStreamingImages) {
        await camera.stopImageStream();
      }
    } finally {
      try {
        await drain;
      } finally {
        await camera?.dispose();
      }
    }
  }
}

/// Rotation of the unmirrored sensor buffer. The SDK applies it to the sent video; mirror is a
/// local display choice. Apple supplies its pixel buffers in the controller's device orientation.
int callFrameRotation(CameraDescription camera, DeviceOrientation orientation) {
  if (defaultTargetPlatform == TargetPlatform.iOS) return 0;
  final compensation = switch (orientation) {
    DeviceOrientation.portraitUp => 0,
    DeviceOrientation.landscapeLeft => 90,
    DeviceOrientation.portraitDown => 180,
    DeviceOrientation.landscapeRight => 270,
  };
  final signed = camera.lensDirection == CameraLensDirection.front
      ? compensation
      : -compensation;
  return (camera.sensorOrientation + signed + 360) % 360;
}
