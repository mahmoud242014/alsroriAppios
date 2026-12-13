import 'package:camera/camera.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show DeviceOrientation;

/// The phone's own camera, open while the studio form is being filled.
///
/// The site's studio shows the camera before the host presses start, and the app has to look the
/// same at that moment. This is a plain preview, not an Agora one: the app has no app id until the
/// site answers the start, so the channel joins later and takes the picture over from here.
class LiveCameraPreview extends StatefulWidget {
  const LiveCameraPreview({super.key});

  @override
  LiveCameraPreviewState createState() => LiveCameraPreviewState();
}

class LiveCameraPreviewState extends State<LiveCameraPreview> {
  CameraController? _camera;
  String? _problem;
  bool _released = false;

  /// Gives the camera up, and answers when it has actually let go.
  ///
  /// Two owners of one camera is how the studio came to say "the camera could not start" while the
  /// room was already live on the site: this preview held the camera through the `camera` plugin at
  /// the moment the Agora channel tried to open the same one for publishing. The studio calls this
  /// before it joins, so the channel is the only owner by the time it publishes.
  Future<void> release() async {
    final c = _camera;
    _camera = null;
    if (mounted) setState(() => _released = true);
    if (c == null) return;
    try {
      await c.dispose();
    } catch (_) {
      /* a controller that will not close still releases the device on its own teardown */
    }
  }

  @override
  void initState() {
    super.initState();
    _open();
  }

  Future<void> _open() async {
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        if (mounted) setState(() => _problem = tr('This phone has no camera.'));
        return;
      }
      final front = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.front,
        orElse: () => cameras.first,
      );
      final controller = CameraController(front, ResolutionPreset.high, enableAudio: false);
      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() => _camera = controller);
    } catch (_) {
      /* a refused permission and a busy camera look the same from here: say one plain sentence */
      if (mounted) setState(() => _problem = tr('The camera did not open. Allow the camera and try again.'));
    }
  }

  @override
  void dispose() {
    _camera?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_released) {
      /* the channel has the camera now: this says so instead of drawing a dead frame */
      return Center(
        key: const ValueKey('live_camera_handover'),
        child: Text(tr('Opening the camera…'), style: const TextStyle(color: Colors.white70)),
      );
    }
    final camera = _camera;
    if (camera != null && camera.value.isInitialized) {
      return _fit(camera);
    }
    return Container(
      color: const Color(0xFF15171A),
      alignment: Alignment.center,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.videocam_outlined, color: Colors.white24, size: 56),
        const SizedBox(height: 10),
        Text(_problem ?? tr('Opening the camera…'),
            key: const ValueKey('live_camera_state'),
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white38, fontSize: 12)),
      ]),
    );
  }

  /// The picture fills its frame the way the site's preview does (`object-fit: cover`), and it
  /// follows the phone: the preview's own size turns with the device, so holding the phone the
  /// other way gives a frame the other way instead of a small picture in a black portrait box.
  Widget _fit(CameraController camera) {
    final size = _pictureSize(camera.value);
    final preview = CameraPreview(camera, key: const ValueKey('live_camera_preview'));
    if (size == null) return preview;
    return ClipRect(
      child: SizedBox.expand(
        child: FittedBox(
          fit: BoxFit.cover,
          child: SizedBox(width: size.width, height: size.height, child: preview),
        ),
      ),
    );
  }

  /// The preview's size as it is drawn: the camera reports it in the sensor's own landscape
  /// orientation, and it is the other way round when the phone is held portrait.
  Size? _pictureSize(CameraValue value) {
    final reported = value.previewSize;
    if (reported == null || reported.width <= 0 || reported.height <= 0) return null;
    final landscape = const [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]
        .contains(value.deviceOrientation);
    return landscape ? Size(reported.width, reported.height) : Size(reported.height, reported.width);
  }
}
