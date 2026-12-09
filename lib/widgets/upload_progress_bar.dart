import 'dart:async';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../utilities/upload_activity.dart';
import 'upload_queue_view.dart';

/// Test seam: replaces the background service's progress stream, so a widget test can drive the bar
/// without a service.
Stream<Map<String, dynamic>>? debugUploadProgress;

/// Progress the system's upload reports while it runs outside the app.
Stream<Map<String, dynamic>> uploadProgressStream() =>
    debugUploadProgress ??
    FlutterBackgroundService()
        .on('uploadProgress')
        .where((e) => e != null)
        .map((e) => Map<String, dynamic>.from(e!));

/// The thin upload bar, over whatever screen the person is on.
///
/// One bar for the whole job: it starts when a post starts uploading, follows the person around the
/// app, and leaves on its own when the job is done. A job that ended with a failed file does not
/// leave: it turns into a row the person can tap to see which file failed and why.
class UploadProgressHost extends ConsumerStatefulWidget {
  const UploadProgressHost({super.key, required this.child, this.navigatorKey});

  final Widget child;

  /// The app's own navigator. The bar lives above it (it has to be over every screen), so a sheet
  /// opened from the bar is opened through this key rather than through the bar's own context.
  final GlobalKey<NavigatorState>? navigatorKey;

  @override
  ConsumerState<UploadProgressHost> createState() => _UploadProgressHostState();
}

class _UploadProgressHostState extends ConsumerState<UploadProgressHost> {
  StreamSubscription<Map<String, dynamic>>? _sub;

  @override
  void initState() {
    super.initState();
    try {
      _sub = uploadProgressStream().listen(_onProgress, onError: (_) {});
    } catch (_) {
      /* no service on this platform: the in-app upload still drives the bar */
    }
  }

  void _onProgress(Map<String, dynamic> event) {
    final files = (event['files'] as num?)?.toInt() ?? 0;
    if (files <= 0 || !mounted) return;
    final index = (event['index'] as num?)?.toInt() ?? 0;
    final sent = (event['sent'] as num?)?.toDouble() ?? 0;
    final total = (event['total'] as num?)?.toDouble() ?? 0;
    final within = total <= 0 ? 0.0 : (sent / total).clamp(0.0, 1.0);
    final fraction = ((index + within) / files).clamp(0.0, 1.0).toDouble();
    ref.read(uploadActivityProvider.notifier).backgroundProgress(fraction,
        total: files, finished: index);
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final activity = ref.watch(uploadActivityProvider);
    if (!activity.visible) return widget.child;
    /* the bar takes its own room at the top instead of covering the app's own header: the app
       below it is told the status bar is already accounted for, so nothing jumps or doubles up */
    return Column(children: [
      SafeArea(
        bottom: false,
        child: UploadProgressBar(
            activity: activity, navigatorKey: widget.navigatorKey),
      ),
      Expanded(
        child: MediaQuery.removePadding(
          context: context,
          removeTop: true,
          child: widget.child,
        ),
      ),
    ]);
  }
}

/// The bar itself: a hairline while it works, a row he can tap when something failed.
class UploadProgressBar extends StatelessWidget {
  const UploadProgressBar(
      {super.key, required this.activity, this.navigatorKey});

  final UploadActivityState activity;
  final GlobalKey<NavigatorState>? navigatorKey;

  void _open(BuildContext context) {
    final from = navigatorKey?.currentContext ?? context;
    try {
      showModalBottomSheet<void>(
        context: from,
        showDragHandle: true,
        builder: (_) => UploadsSheet(activity: activity),
      );
    } catch (_) {
      /* nowhere to show it: the row still says what happened, which is the part that matters */
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (!activity.visible) return const SizedBox.shrink();
    if (activity.failed) {
      final n = activity.failures.length;
      /* the chevron points the way the language reads: right in English, left in Arabic */
      final rtl = Directionality.of(context) == ui.TextDirection.rtl;
      return Material(
        color: scheme.errorContainer,
        child: InkWell(
          key: const Key('upload_bar_failed'),
          onTap: () => _open(context),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            child: Row(children: [
              Icon(Icons.error_outline, size: 18, color: scheme.onErrorContainer),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  n == 1
                      ? tr('A file did not upload. Tap to see why.')
                      : tr('Some files did not upload. Tap to see why.'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: scheme.onErrorContainer),
                ),
              ),
              Icon(rtl ? Icons.chevron_left : Icons.chevron_right,
                  size: 18, color: scheme.onErrorContainer),
            ]),
          ),
        ),
      );
    }
    final body = Theme.of(context).textTheme.bodyMedium;
    return GestureDetector(
      key: const Key('upload_bar'),
      behavior: HitTestBehavior.opaque,
      onTap: () => _open(context),
      child: DefaultTextStyle.merge(
        style: body,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(
          height: 3,
          child: LinearProgressIndicator(
            value: activity.fraction,
            minHeight: 3,
            backgroundColor: scheme.surfaceContainerHighest.withValues(alpha: 0.6),
            valueColor: AlwaysStoppedAnimation<Color>(scheme.primary),
          ),
        ),
        if (activity.note != null && activity.note!.isNotEmpty)
          Container(
            width: double.infinity,
            color: scheme.surface.withValues(alpha: 0.92),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            child: Text(activity.note!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 12,
                    fontFamily: body?.fontFamily,
                    color: scheme.onSurfaceVariant)),
          ),
        ]),
      ),
    );
  }
}

/// What tapping the bar opens: the files in this job, each with its own state and reason.
class UploadsSheet extends StatelessWidget {
  const UploadsSheet({super.key, required this.activity});

  final UploadActivityState activity;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final queue = activity.queue;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              activity.failed ? tr('Upload failed') : tr('Uploading'),
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            Text(
              activity.total > 0
                  ? '${activity.finished}/${activity.total}'
                  : '${activity.percent}%',
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            if (queue != null)
              UploadQueueView(queue: queue)
            else
              for (final f in activity.failures)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Icon(Icons.error_outline, size: 16, color: scheme.error),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(f.readable,
                          style: TextStyle(fontSize: 13, color: scheme.onSurface)),
                    ),
                  ]),
                ),
          ],
        ),
      ),
    );
  }
}
