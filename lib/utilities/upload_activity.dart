import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'upload_queue.dart';

/// Where the upload bar stands.
///
/// [idle] is "nothing to show". [running] is a job on its way. [done] is a job that finished
/// cleanly and is on its way out, so the bar disappears without a word. [failed] is a job that
/// ended with at least one file the site refused: it stays on screen until the person looks at it.
/// [background] is a job the system is finishing while the app is elsewhere.
enum UploadPhase { idle, running, done, failed, background }

/// One file that did not make it, with the reason the site or the connection gave.
@immutable
class UploadFailure {
  const UploadFailure({required this.name, this.reason});
  final String name;
  final String? reason;

  String get readable => (reason ?? '').trim().isEmpty
      ? name
      : '$name · ${reason!.trim()}';
}

/// What the thin bar at the top of the app draws: one job, its share of the work done, and any
/// file that failed. The bar is not per file and not per screen: there is one upload happening at
/// a time, and it looks the same wherever the person has navigated to.
@immutable
class UploadActivityState {
  const UploadActivityState({
    this.phase = UploadPhase.idle,
    this.fraction = 0,
    this.total = 0,
    this.finished = 0,
    this.failures = const <UploadFailure>[],
    this.queue,
    this.note,
  });

  final UploadPhase phase;

  /// 0..1 across the whole job, files weighted equally.
  final double fraction;
  final int total;
  final int finished;
  final List<UploadFailure> failures;

  /// The live queue while this app is the one sending. Null for a job the system is finishing.
  final UploadQueue? queue;

  /// A short line under the bar, such as "Continuing in the background".
  final String? note;

  bool get visible => phase != UploadPhase.idle && phase != UploadPhase.done;
  bool get failed => phase == UploadPhase.failed;
  int get percent => (fraction * 100).round();

  UploadActivityState copyWith({
    UploadPhase? phase,
    double? fraction,
    int? total,
    int? finished,
    List<UploadFailure>? failures,
    UploadQueue? queue,
    String? note,
    bool clearNote = false,
  }) =>
      UploadActivityState(
        phase: phase ?? this.phase,
        fraction: fraction ?? this.fraction,
        total: total ?? this.total,
        finished: finished ?? this.finished,
        failures: failures ?? this.failures,
        queue: queue ?? this.queue,
        note: clearNote ? null : (note ?? this.note),
      );
}

/// The one place that knows what the upload bar should say.
///
/// The composer hands its queue here when a post starts uploading, so the bar can follow it from
/// any screen; the background service reports through [backgroundProgress] and [backgroundDone]
/// while the app is elsewhere.
class UploadActivityNotifier extends Notifier<UploadActivityState> {
  UploadQueue? _watching;

  @override
  UploadActivityState build() {
    ref.onDispose(() {
      _watching?.removeListener(_fromQueue);
      _watching = null;
    });
    return const UploadActivityState();
  }

  /// A post started uploading here, in this app. The bar follows [queue] until it settles.
  void begin(UploadQueue queue) {
    if (!identical(_watching, queue)) {
      _watching?.removeListener(_fromQueue);
      _watching = queue..addListener(_fromQueue);
    }
    state = UploadActivityState(
      phase: UploadPhase.running,
      total: queue.items.length,
      queue: queue,
    );
    _fromQueue();
  }

  /// The app handed the job to the system: it keeps going while the person uses the app or leaves.
  void handedOff(String? note) {
    if (!state.visible) return;
    state = state.copyWith(phase: UploadPhase.background, note: note);
  }

  /// Progress reported by the system's upload, 0..1 across the job.
  void backgroundProgress(double fraction, {int? total, int? finished}) {
    if (state.phase == UploadPhase.failed) return;
    state = state.copyWith(
      phase: UploadPhase.background,
      fraction: fraction.clamp(0.0, 1.0).toDouble(),
      total: total ?? state.total,
      finished: finished ?? state.finished,
    );
  }

  /// The system's upload ended: quiet when it worked, sticky when it did not.
  void backgroundDone({List<UploadFailure> failures = const []}) {
    state = UploadActivityState(
      phase: failures.isEmpty ? UploadPhase.done : UploadPhase.failed,
      fraction: failures.isEmpty ? 1 : state.fraction,
      total: state.total,
      finished: state.finished,
      failures: failures,
    );
    _scheduleClearWhenClean();
  }

  /// The person looked at the failure: the bar goes away.
  void dismiss() {
    _watching?.removeListener(_fromQueue);
    _watching = null;
    state = const UploadActivityState();
  }

  void _fromQueue() {
    final queue = _watching;
    if (queue == null) return;
    final items = queue.items;
    final total = items.length;
    if (total == 0) return;
    final done = items.where((i) => i.state == UploadState.done).length;
    final sentFraction = items.fold<double>(
            0, (sum, i) => sum + (i.state == UploadState.done ? 1.0 : i.fraction)) /
        total;
    final failures = [
      for (final i in items)
        if (i.state == UploadState.failed)
          UploadFailure(name: i.name, reason: i.error),
    ];
    final active = queue.pending;
    if (failures.isNotEmpty && active == 0 && !queue.isRunning) {
      state = UploadActivityState(
        phase: UploadPhase.failed,
        fraction: sentFraction,
        total: total,
        finished: done,
        failures: failures,
        queue: queue,
      );
      return;
    }
    if (active == 0 && !queue.isRunning) {
      /* nothing left and nothing failed: the job is over, the bar has nothing to say */
      state = UploadActivityState(
        phase: UploadPhase.done,
        fraction: 1,
        total: total,
        finished: done,
        queue: queue,
      );
      _scheduleClearWhenClean();
      return;
    }
    state = state.copyWith(
      phase: state.phase == UploadPhase.background
          ? UploadPhase.background
          : UploadPhase.running,
      fraction: sentFraction,
      total: total,
      finished: done,
      failures: failures,
      queue: queue,
    );
  }

  /// A finished, clean job leaves the bar behind quietly after a moment, so it is seen to complete
  /// rather than blinking out.
  void _scheduleClearWhenClean() {
    Future<void>.delayed(const Duration(milliseconds: 900), () {
      if (state.phase == UploadPhase.done) {
        _watching?.removeListener(_fromQueue);
        _watching = null;
        state = const UploadActivityState();
      }
    });
  }
}

final uploadActivityProvider =
    NotifierProvider<UploadActivityNotifier, UploadActivityState>(
        UploadActivityNotifier.new);
