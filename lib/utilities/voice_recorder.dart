import 'dart:io';

import 'package:flutter/material.dart';

// Import Third Party Packages
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:easy_localization/easy_localization.dart';

// Import App Files
import '../widgets/snackbar.dart';
import 'functions.dart';

class VoiceRecorder {
  static final VoiceRecorder _instance = VoiceRecorder._internal();
  factory VoiceRecorder() => _instance;
  VoiceRecorder._internal();

  final AudioRecorder _recorder = AudioRecorder();
  String? _fileName;
  String? _recordPath;
  bool _isRecording = false;

  bool get isRecording => _isRecording;

  Future<void> startRecording({
    required BuildContext context,
    required Function(bool isRecording) setRecordingState,
  }) async {
    if (_isRecording) return;

    /* Two separate checks guard the mic: the app's own permission plugin and the recorder's.
       The old code asked the app first and then the recorder, and when the second answer was
       no it fell out of the function with no recording and no message at all, which is exactly
       "the recording does nothing after I allow it". Ask the recorder first (it raises the
       system dialog itself), fall back to the app's request, and never leave the tap silent. */
    var allowed = await _recorder.hasPermission();
    if (!allowed) {
      final requested = await requestMicPermission();
      if (requested) allowed = await _recorder.hasPermission();
    }
    if (!allowed) {
      ScaffoldMessenger.of(context)
        ..removeCurrentSnackBar()
        ..showSnackBar(
          snackBarError(tr('Microphone permission not granted')),
        );
      return;
    }

    try {
      final directory = await getTemporaryDirectory();
      _fileName = '${DateTime.now().millisecondsSinceEpoch}.m4a';
      _recordPath = '${directory.path}/$_fileName';
      await _recorder.start(const RecordConfig(), path: _recordPath!);
      _isRecording = true;
      setRecordingState(true);
    } catch (e) {
      _isRecording = false;
      setRecordingState(false);
      ScaffoldMessenger.of(context)
        ..removeCurrentSnackBar()
        ..showSnackBar(
          snackBarError(tr('Failed to start recording')),
        );
    }
  }

  Future<String?> stopRecording({
    required BuildContext context,
    required Function(bool isRecording) setRecordingState,
  }) async {
    if (!_isRecording || _recordPath == null) return null;
    try {
      await _recorder.stop();
      _isRecording = false;
      setRecordingState(false);
      final response = await sendAPIRequest(
        'data/upload',
        method: 'UPLOAD',
        rawBody: true,
        body: <String, String>{
          'type': 'audio',
          'handle': 'voice_notes',
          'multiple': 'false',
          'name': _fileName!,
          'guid': getGUID(),
        },
        files: [_recordPath!],
      );
      final stored = uploadSourceOf(response);
      if (response['statusCode'] == 200 && stored != null) {
        return stored;
      } else {
        ScaffoldMessenger.of(context)
          ..removeCurrentSnackBar()
          ..showSnackBar(
            snackBarError(response['body']['message']),
          );
      }
    } catch (e) {
      _isRecording = false;
      setRecordingState(false);
      ScaffoldMessenger.of(context)
        ..removeCurrentSnackBar()
        ..showSnackBar(
          snackBarError(tr('Failed to stop recording')),
        );
    }
    return null;
  }

  /// Stops a recording and throws it away: nothing is uploaded and nothing is sent.
  Future<void> cancelRecording({
    required BuildContext context,
    required Function(bool isRecording) setRecordingState,
  }) async {
    if (!_isRecording) return;
    try {
      await _recorder.stop();
    } catch (_) {
      /* the recorder may already have stopped itself; the file is discarded either way */
    }
    final path = _recordPath;
    _isRecording = false;
    _recordPath = null;
    _fileName = null;
    setRecordingState(false);
    if (path != null) {
      try {
        final f = File(path);
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
  }

  Future<void> dispose() async {
    if (_isRecording) {
      await _recorder.stop();
      _isRecording = false;
    }
    await _recorder.dispose();
  }
}
