import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

/// A waiting time as m:ss, never negative.
String formatLockout(Duration d) {
  final left = d.isNegative ? Duration.zero : d;
  final m = left.inMinutes;
  final s = left.inSeconds % 60;
  return '$m:${s.toString().padLeft(2, '0')}';
}

/// How long is left before a locked-out account may try again, ticking down once a second.
///
/// The countdown only exists because the site said how long to wait (or because a lockout message
/// carried no wait and the app falls back to a short backoff); it is not a guess at the site's
/// rules. When it reaches zero it tells the caller, which lets the sign-in button come back.
class LockoutNotice extends StatefulWidget {
  const LockoutNotice({super.key, required this.remaining, this.onFinished, this.message});

  final Duration remaining;
  final VoidCallback? onFinished;

  /// The site's own words about the lockout, shown under the clock.
  final String? message;

  @override
  State<LockoutNotice> createState() => _LockoutNoticeState();
}

class _LockoutNoticeState extends State<LockoutNotice> {
  late Duration _left = widget.remaining;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void didUpdateWidget(LockoutNotice old) {
    super.didUpdateWidget(old);
    if (old.remaining != widget.remaining) {
      _left = widget.remaining;
      _start();
    }
  }

  void _start() {
    _timer?.cancel();
    if (_left <= Duration.zero) {
      widget.onFinished?.call();
      return;
    }
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;
      setState(() => _left = _left - const Duration(seconds: 1));
      if (_left <= Duration.zero) {
        t.cancel();
        widget.onFinished?.call();
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      key: const Key('lockout_notice'),
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: theme.colorScheme.errorContainer.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Icon(Icons.lock_clock_outlined, size: 18, color: theme.colorScheme.error),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${tr('Try again in')} ${formatLockout(_left)}',
                  key: const Key('lockout_countdown'),
                  style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                ),
                if (widget.message != null && widget.message!.trim().isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      widget.message!,
                      key: const Key('lockout_message'),
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
