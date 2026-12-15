import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/feed/live_studio_screen.dart'
    show handOverCamera;

/// The studio said "the camera could not start" while the room was already live, because the
/// phone's camera was still held by the studio's own preview when the channel tried to open it.
/// One camera, one owner, and the order is what makes that true.
void main() {
  test('the preview lets go of the camera before the channel opens it',
      () async {
    final order = <String>[];
    await handOverCamera(
      release: () async => order.add('release'),
      start: () async => order.add('start'),
    );
    expect(order, ['release', 'start']);
  });

  test('a preview that fails to release does not start the publish anyway',
      () async {
    var started = false;
    await expectLater(
      handOverCamera(
        release: () async => throw StateError('camera would not close'),
        start: () async => started = true,
      ),
      throwsA(isA<StateError>()),
    );
    expect(started, isFalse,
        reason: 'a second owner is what breaks the publish');
  });
  test('studio start remains blocked until the camera actually releases',
      () async {
    final released = Completer<void>();
    var started = false;
    final handover = handOverCamera(
      release: () => released.future,
      start: () async => started = true,
    );
    await Future<void>.value();
    expect(started, isFalse);
    released.complete();
    await handover;
    expect(started, isTrue);
  });
}
