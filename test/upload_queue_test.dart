import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/upload_queue.dart';
import 'package:alsrori_app/utilities/upload_job.dart';
import 'package:alsrori_app/widgets/upload_queue_view.dart';

/// The queue is what a person sees while files go up: one row per file, its own percentage, its own
/// cancel, and its own retry when it fails. These tests hold it to that with a runner that never
/// touches a network.
void main() {
  UploadItem item(String id, {String kind = 'photos'}) =>
      UploadItem(id: id, path: '/tmp/$id.jpg', name: '$id.jpg', kind: kind);

  test('sends one file at a time, in order, and keeps the sources in that order', () async {
    final running = <String>[];
    var overlap = false;
    final queue = UploadQueue(
      run: (it, {required onProgress, required isCancelled}) async {
        if (running.isNotEmpty) overlap = true;
        running.add(it.id);
        onProgress(50, 100);
        onProgress(100, 100);
        await Future<void>.delayed(Duration.zero);
        running.remove(it.id);
        return UploadResult.done('src-${it.id}');
      },
    );
    queue.add([item('a'), item('b'), item('c')]);
    await queue.start();
    expect(overlap, isFalse);
    expect(running, isEmpty);
    expect(queue.items.map((i) => i.state), everyElement(UploadState.done));
    expect(queue.sources, ['src-a', 'src-b', 'src-c']);
    expect(queue.pending, 0);
    expect(queue.hasFailure, isFalse);
  });

  test('a file that fails keeps its own error, and the files after it still go', () async {
    final queue = UploadQueue(
      run: (it, {required onProgress, required isCancelled}) async {
        onProgress(10, 100);
        if (it.id == 'b') return const UploadResult.failed('network is gone');
        return UploadResult.done('src-${it.id}');
      },
    );
    queue.add([item('a'), item('b'), item('c')]);
    await queue.start();
    expect(queue.byId('a')!.state, UploadState.done);
    expect(queue.byId('b')!.state, UploadState.failed);
    expect(queue.byId('b')!.error, 'network is gone');
    expect(queue.byId('c')!.state, UploadState.done);
    expect(queue.hasFailure, isTrue);
    /* nothing that failed is offered to the publish call */
    expect(queue.sources, ['src-a', 'src-c']);
  });

  test('retrying a failed file sends that file only and leaves the finished ones alone', () async {
    final sent = <String>[];
    var failOnce = true;
    final queue = UploadQueue(
      run: (it, {required onProgress, required isCancelled}) async {
        sent.add(it.id);
        if (it.id == 'b' && failOnce) {
          failOnce = false;
          return const UploadResult.failed('dropped');
        }
        return UploadResult.done('src-${it.id}');
      },
    );
    queue.add([item('a'), item('b')]);
    await queue.start();
    expect(sent, ['a', 'b']);
    expect(queue.hasFailure, isTrue);

    await queue.retry('b');
    expect(sent, ['a', 'b', 'b']);
    expect(queue.hasFailure, isFalse);
    expect(queue.sources, ['src-a', 'src-b']);
  });

  test('a queued file that is cancelled never goes up', () async {
    final sent = <String>[];
    final queue = UploadQueue(
      run: (it, {required onProgress, required isCancelled}) async {
        sent.add(it.id);
        return UploadResult.done('src-${it.id}');
      },
    );
    queue.add([item('a'), item('b')]);
    queue.cancel('b');
    await queue.start();
    expect(sent, ['a']);
    expect(queue.byId('b')!.state, UploadState.cancelled);
    expect(queue.sources, ['src-a']);
  });

  test('cancelling a file that is already sending reports cancelled, not failed', () async {
    final started = Completer<void>();
    late UploadQueue queue;
    queue = UploadQueue(
      run: (it, {required onProgress, required isCancelled}) async {
        started.complete();
        onProgress(20, 100);
        /* stand in for a request that is stopped by the person */
        await Future<void>.delayed(const Duration(milliseconds: 20));
        if (isCancelled()) return const UploadResult.cancelled();
        return UploadResult.done('src-${it.id}');
      },
    );
    queue.add([item('a')]);
    final run = queue.start();
    await started.future;
    queue.cancel('a');
    await run;
    expect(queue.byId('a')!.state, UploadState.cancelled);
    expect(queue.hasFailure, isFalse);
    expect(queue.sources, isEmpty);
  });

  test('progress fills the row: bytes, percentage and a full bar when done', () async {
    final queue = UploadQueue(
      run: (it, {required onProgress, required isCancelled}) async {
        onProgress(250, 1000);
        return UploadResult.done('src-${it.id}');
      },
    );
    queue.add([item('a')]);
    await queue.start();
    final a = queue.byId('a')!;
    expect(a.bytes, 1000);
    expect(a.percent, 100);
    expect(a.fraction, 1);
  });

  testWidgets('the queue shows a bar, a percentage, a cancel and a retry', (tester) async {
    late UploadQueue queue;
    queue = UploadQueue(
      run: (it, {required onProgress, required isCancelled}) async {
        onProgress(300, 1000);
        return const UploadResult.failed('the connection dropped');
      },
    );
    final one = item('a', kind: 'video');
    one.bytes = 1000;
    one.sent = 300;
    one.state = UploadState.uploading;
    final two = item('b', kind: 'video');
    two.bytes = 500;
    two.state = UploadState.failed;
    two.error = 'the connection dropped';
    queue.add([one, two]);

    String? cancelled;
    String? retried;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: UploadQueueView(
            queue: queue,
            onCancel: (id) => cancelled = id,
            onRetry: (id) => retried = id,
          ),
        ),
      ),
    ));
    expect(find.byKey(const ValueKey('upload_queue')), findsOneWidget);
    expect(find.textContaining('30%'), findsOneWidget);
    expect(find.byKey(const ValueKey('upload_bar_a')), findsOneWidget);
    expect(find.textContaining('the connection dropped'), findsWidgets);

    await tester.tap(find.byKey(const ValueKey('upload_cancel_a')));
    await tester.tap(find.byKey(const ValueKey('upload_retry_b')));
    expect(cancelled, 'a');
    expect(retried, 'b');
  });

  test('photos go side by side, and the sources still follow the order they were chosen',
      () async {
    var live = 0;
    var peak = 0;
    final queue = UploadQueue(
      concurrency: 3,
      run: (it, {required onProgress, required isCancelled}) async {
        live++;
        if (live > peak) peak = live;
        onProgress(1, 10);
        /* the last one to start finishes first, so order cannot come from finishing order */
        await Future<void>.delayed(Duration(milliseconds: it.id == 'a' ? 30 : 5));
        live--;
        return UploadResult.done('src-${it.id}');
      },
    );
    queue.add([item('a'), item('b'), item('c'), item('d')]);
    await queue.start();
    expect(peak, 3, reason: 'three photos at a time, never more');
    expect(queue.sources, ['src-a', 'src-b', 'src-c', 'src-d']);
    expect(queue.items.map((i) => i.state), everyElement(UploadState.done));
  });

  test('a video goes alone even when photos are queued behind it', () async {
    var live = 0;
    var videoOverlap = false;
    final queue = UploadQueue(
      concurrency: 3,
      run: (it, {required onProgress, required isCancelled}) async {
        live++;
        if (!it.isPhoto && live > 1) videoOverlap = true;
        await Future<void>.delayed(const Duration(milliseconds: 5));
        live--;
        return UploadResult.done('src-${it.id}');
      },
    );
    final clip = item('clip', kind: 'video');
    queue.add([item('a'), item('b'), clip, item('c')]);
    await queue.start();
    expect(videoOverlap, isFalse, reason: 'the chunked video must never share the connection');
    expect(queue.sources.length, 4);
  });

  test('a re-encoded video is what the queue and the background job send', () {
    final item = UploadItem(
      id: 'i1',
      path: '/tmp/reel_original.mp4',
      name: 'reel.mp4',
      kind: 'reel',
    );
    expect(item.uploadPath, '/tmp/reel_original.mp4');
    item.preparedPath = '/tmp/reel_1080p.mp4';
    expect(item.uploadPath, '/tmp/reel_1080p.mp4',
        reason: 'the smaller copy is the one that goes up');

    final job = UploadJob(
      files: [UploadJobFile(path: item.uploadPath, kind: item.kind, name: item.name)],
      publish: const {'text': 'hi'},
      token: 't',
      lang: 'ar',
    );
    final back = UploadJob.decode(job.encode())!;
    expect(back.files.single.path, '/tmp/reel_1080p.mp4',
        reason: 'a hand-off to the background service keeps the prepared file');
  });
}
