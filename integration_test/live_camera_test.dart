import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'package:alsrori_app/widgets/live_camera_preview.dart';

/// The camera half of going live, on a real Android runtime rather than on a test machine that has
/// no camera at all.
///
/// The studio told a host "the camera could not start" while the room was already live, and the app
/// had thrown the reason away. This is the smallest thing that would have caught it: open the
/// studio's own preview on an emulator with an emulated camera and require a live controller, not a
/// placeholder and not an error sentence.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the studio camera opens on a real Android runtime', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: LiveCameraPreview()),
    ));

    /* the plugin asks for permission, opens the device and delivers its first frame: give it real
       time, because a camera does not open inside a fake clock */
    var opened = false;
    for (var i = 0; i < 60 && !opened; i++) {
      await tester.pump(const Duration(milliseconds: 200));
      await Future<void>.delayed(const Duration(milliseconds: 200));
      opened = find.byType(CameraPreview).evaluate().isNotEmpty;
    }

    expect(find.text('The camera did not open. Allow the camera and try again.'), findsNothing,
        reason: 'a refused or busy camera says so, and that is a failure here');
    expect(find.text('This phone has no camera.'), findsNothing,
        reason: 'an emulator without a camera is not a pass');
    expect(opened, isTrue, reason: 'the camera must open and deliver a preview');
  });

  testWidgets('the preview lets go of the camera when the channel asks for it', (tester) async {
    final key = GlobalKey<LiveCameraPreviewState>();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: LiveCameraPreview(key: key)),
    ));
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 200));
      await Future<void>.delayed(const Duration(milliseconds: 200));
      if (find.byType(CameraPreview).evaluate().isNotEmpty) break;
    }
    expect(find.byType(CameraPreview), findsOneWidget);

    await key.currentState!.release();
    await tester.pump();
    expect(find.byType(CameraPreview), findsNothing,
        reason: 'the channel can only own the camera if this one let go');
    expect(find.byKey(const ValueKey('live_camera_handover')), findsOneWidget);
  });
}
