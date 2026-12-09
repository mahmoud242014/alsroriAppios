import 'package:alsrori_app/utilities/upload_activity.dart';
import 'package:alsrori_app/utilities/upload_queue.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// The bar's brain: one job, its share done, and the files that failed kept visible.
void main() {
  UploadQueue queueOf(List<UploadItem> items) => UploadQueue(
        run: (item,
                {required void Function(int sent, int total) onProgress,
                required bool Function() isCancelled}) async =>
            const UploadResult.done('https://example.invalid/x'),
      )..add(items);

  UploadItem file(String id, {int bytes = 100}) =>
      UploadItem(id: id, path: '/tmp/$id', name: '$id.mp4', kind: 'video', bytes: bytes);

  late ProviderContainer container;
  setUp(() {
    container = ProviderContainer();
    addTearDown(container.dispose);
  });
  UploadActivityNotifier act() => container.read(uploadActivityProvider.notifier);
  UploadActivityState now() => container.read(uploadActivityProvider);

  test('a job that starts shows a bar at zero', () {
    final q = queueOf([file('a'), file('b')]);
    act().begin(q);
    expect(now().phase, UploadPhase.running);
    expect(now().visible, isTrue);
    expect(now().total, 2);
    expect(now().fraction, 0);
  });

  test('the bar follows the files, one job not one bar per file', () {
    final q = queueOf([file('a'), file('b')]);
    act().begin(q);
    q.items[0]
      ..state = UploadState.uploading
      ..sent = 50;
    q.items[1]
      ..state = UploadState.uploading
      ..sent = 10;
    q.notifyListeners();
    expect(now().fraction, closeTo(0.3, 0.001));
    q.items[0].state = UploadState.done;
    q.items[1].sent = 50;
    q.notifyListeners();
    expect(now().fraction, closeTo(0.75, 0.001));
  });

  test('a failure stays on screen with the file and the reason', () async {
    final q = queueOf([file('a'), file('b')]);
    act().begin(q);
    q.items[0].state = UploadState.done;
    q.items[1]
      ..state = UploadState.failed
      ..error = 'the site said no';
    q.notifyListeners();
    expect(now().phase, UploadPhase.failed);
    expect(now().visible, isTrue);
    expect(now().failures.single.name, 'b.mp4');
    expect(now().failures.single.readable, contains('the site said no'));
  });

  test('a clean finish leaves quietly instead of hanging around', () async {
    final q = queueOf([file('a')]);
    act().begin(q);
    q.items[0].state = UploadState.done;
    q.notifyListeners();
    expect(now().phase, UploadPhase.done);
    expect(now().visible, isFalse);
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    expect(now().phase, UploadPhase.idle);
  });

  test('a job handed to the system keeps the bar up and follows its progress', () {
    final q = queueOf([file('a'), file('b')]);
    act().begin(q);
    act().handedOff('Continuing in the background');
    expect(now().phase, UploadPhase.background);
    expect(now().note, 'Continuing in the background');
    act().backgroundProgress(0.5, total: 2, finished: 1);
    expect(now().fraction, 0.5);
    act().backgroundDone();
    expect(now().phase, UploadPhase.done);
  });

  test('a system job that failed stays up too', () {
    act().backgroundProgress(0.4, total: 2, finished: 0);
    act().backgroundDone(failures: const [
      UploadFailure(name: 'a.mp4', reason: 'the site said no')
    ]);
    expect(now().phase, UploadPhase.failed);
    expect(now().visible, isTrue);
  });

  test('dismissing a failure takes the bar away', () {
    final q = queueOf([file('a')]);
    act().begin(q);
    q.items[0]
      ..state = UploadState.failed
      ..error = 'no';
    q.notifyListeners();
    expect(now().visible, isTrue);
    act().dismiss();
    expect(now().visible, isFalse);
    expect(now().phase, UploadPhase.idle);
  });
}
