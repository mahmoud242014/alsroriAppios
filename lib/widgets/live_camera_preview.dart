import 'package:camera/camera.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

/// The phone's own camera, open while the studio form is being filled.
///
/// The site's studio shows the camera before the host presses start, and the app has to look the
/// same at that moment. This is a plain preview, not an Agora one: the app has no app id until the
/// site answers the start, so the channel joins later and takes the picture over from here.
class LiveCameraPreview extends StatefulWidget {
  const LiveCameraPreview({super.key});

  @override
  State<LiveCameraPreview> createState() => _LiveCameraPreviewState();
}

class _LiveCameraPreviewState extends State<LiveCameraPreview> {
  CameraController? _camera;
  String? _problem;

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
    final camera = _camera;
    if (camera != null && camera.value.isInitialized) {
      return CameraPreview(camera, key: const ValueKey('live_camera_preview'));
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
}
