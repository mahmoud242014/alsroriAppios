import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../utilities/upload_queue.dart';

/// "1.4 MB", "812 KB": a size a person can read at a glance.
String uploadSize(int bytes) {
  if (bytes <= 0) return '';
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).round()} KB';
  final mb = bytes / (1024 * 1024);
  return mb >= 10 ? '${mb.round()} MB' : '${mb.toStringAsFixed(1)} MB';
}

/// The upload queue as the person sees it: every file, its own bar, its own percentage, its own
/// cancel, and its own retry when it fails. A failed file never hides behind a spinner.
class UploadQueueView extends StatelessWidget {
  const UploadQueueView({
    super.key,
    required this.queue,
    this.onCancel,
    this.onRetry,
  });

  final UploadQueue queue;
  final void Function(String id)? onCancel;
  final void Function(String id)? onRetry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (queue.isEmpty) return const SizedBox.shrink();
    final total = queue.items.length;
    final done = queue.items.where((i) => i.state == UploadState.done).length;
    final failed = queue.items.where((i) => i.state == UploadState.failed).length;
    final active = queue.pending;
    final headline = failed > 0
        ? '${tr('Upload failed')} · $done/$total'
        : active > 0
            ? '${tr('Uploading')} $done/$total'
            : '${tr('Uploaded')} $done/$total';
    return Container(
      key: const Key('upload_queue'),
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
            color: failed > 0
                ? scheme.error.withValues(alpha: 0.45)
                : scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
            child: Row(
              children: [
                Icon(
                    failed > 0
                        ? Icons.error_outline_rounded
                        : active > 0
                            ? Icons.cloud_upload_outlined
                            : Icons.cloud_done_outlined,
                    size: 18,
                    color: failed > 0 ? scheme.error : scheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    headline,
                    key: const Key('upload_queue_headline'),
                    style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: failed > 0 ? scheme.error : scheme.onSurface),
                  ),
                ),
                if (active > 0)
                  SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: scheme.primary),
                  ),
              ],
            ),
          ),
          for (final item in queue.items)
            _UploadRow(
              key: ValueKey('upload_row_${item.id}'),
              item: item,
              onCancel: onCancel,
              onRetry: onRetry,
            ),
          const SizedBox(height: 6),
        ],
      ),
    );
  }
}

class _UploadRow extends StatelessWidget {
  const _UploadRow({
    super.key,
    required this.item,
    this.onCancel,
    this.onRetry,
  });

  final UploadItem item;
  final void Function(String id)? onCancel;
  final void Function(String id)? onRetry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final failed = item.state == UploadState.failed;
    final done = item.state == UploadState.done;
    final cancelled = item.state == UploadState.cancelled;
    final meta = <String>[
      if (uploadSize(item.bytes).isNotEmpty) uploadSize(item.bytes),
      if (item.state == UploadState.uploading) '${item.percent}%',
      if (item.state == UploadState.queued) tr('Waiting'),
      if (done) tr('Done'),
      if (cancelled) tr('Cancelled'),
      if (failed) item.error ?? tr('Upload failed'),
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          _Thumb(item: item),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  item.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 3),
                Text(
                  meta,
                  /* a failure carries the reason now (status, content type, what came back), so
                     the row has to be able to show more than two lines of it */
                  maxLines: failed ? 4 : 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: failed ? scheme.error : scheme.onSurfaceVariant,
                  ),
                ),
                if (item.state == UploadState.uploading ||
                    (done && item.bytes > 0)) ...[
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      key: ValueKey('upload_bar_${item.id}'),
                      value: done ? 1 : item.fraction,
                      minHeight: 4,
                      backgroundColor: scheme.surfaceContainerHighest,
                      color: done ? const Color(0xFF45BD62) : scheme.primary,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 6),
          if (item.isActive)
            IconButton(
              key: ValueKey('upload_cancel_${item.id}'),
              tooltip: tr('Cancel'),
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.close_rounded, size: 18),
              onPressed: onCancel == null ? null : () => onCancel!(item.id),
            )
          else if (failed || cancelled)
            TextButton(
              key: ValueKey('upload_retry_${item.id}'),
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 10),
              ),
              onPressed: onRetry == null ? null : () => onRetry!(item.id),
              child: Text(tr('Retry'),
                  style: const TextStyle(
                      fontSize: 12.5, fontWeight: FontWeight.w700)),
            )
          else
            Padding(
              key: ValueKey('upload_done_${item.id}'),
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Icon(Icons.check_circle_rounded,
                  size: 20, color: const Color(0xFF45BD62)),
            ),
        ],
      ),
    );
  }
}

/// A photo shows itself; a video shows its kind. A thumbnail that cannot be read must not break
/// the row, so a failed decode falls back to the icon.
class _Thumb extends StatelessWidget {
  const _Thumb({required this.item});

  final UploadItem item;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final icon = Icon(
      item.kind == 'photos'
          ? Icons.image_outlined
          : item.kind == 'audio'
              ? Icons.mic_none_rounded
              : Icons.movie_outlined,
      size: 20,
      color: scheme.onSurfaceVariant,
    );
    Widget child = icon;
    if (item.isPhoto) {
      child = Image.file(
        File(item.path),
        width: 42,
        height: 42,
        fit: BoxFit.cover,
        cacheWidth: 126,
        errorBuilder: (_, __, ___) => icon,
      );
    }
    return Container(
      width: 42,
      height: 42,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(10),
      ),
      clipBehavior: Clip.antiAlias,
      alignment: Alignment.center,
      child: child,
    );
  }
}
