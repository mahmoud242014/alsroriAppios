import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// The native video frame hook, off unless the build asks for it.
///
/// Build with `--dart-define=FRAME_PROBE=true` to turn it on. The frame itself is modified in the
/// platform's own code, because the Flutter Agora plugin only offers a read-only copy of it to
/// Dart; this file is the way in and the way to read back what the hook has seen.
const bool frameProbeBuild = bool.fromEnvironment('FRAME_PROBE');

const MethodChannel frameProbeChannel = MethodChannel('alsrori/frame_probe');

/// Puts the hook on the engine behind [handle]. 0 means it is in place; anything else is a failure
/// code from the native side, and -1 means this build has no hook to install.
Future<int> installFrameProbe(int handle, {bool on = true}) async {
  if (!frameProbeBuild || handle == 0) return -1;
  try {
    final result = await frameProbeChannel.invokeMethod<int>('install', {'handle': handle, 'on': on});
    return result ?? -1;
  } catch (_) {
    return -1;
  }
}

/// Frames seen, frames per second, size and pixel format, as one line. Empty when there is no hook.
Future<String> frameProbeStats() async {
  if (!frameProbeBuild) return '';
  try {
    return await frameProbeChannel.invokeMethod<String>('stats') ?? '';
  } catch (_) {
    return '';
  }
}

/// What the hook is doing, on screen, so a device test is read off the phone rather than guessed
/// at from the other end of the call.
class FrameProbeBadge extends StatefulWidget {
  const FrameProbeBadge({super.key});

  @override
  State<FrameProbeBadge> createState() => _FrameProbeBadgeState();
}

class _FrameProbeBadgeState extends State<FrameProbeBadge> {
  String _line = 'probe: starting';
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => _read());
    _read();
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _read() async {
    final line = await frameProbeStats();
    if (!mounted) return;
    setState(() => _line = 'probe: ${line.isEmpty ? 'no answer from the native hook' : line}');
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(_line,
            key: const Key('frame_probe_line'),
            style: const TextStyle(color: Colors.white, fontSize: 10, fontFamily: 'monospace')),
      ),
    );
  }
}
