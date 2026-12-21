import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../utilities/call_message.dart';

/// A call in the conversation, drawn as its own row: what kind it was, which way it went and how
/// long it lasted, in Arabic, so a call he made that nobody answered does not read like one he
/// missed or refused.
///
/// Tapping it calls the person back the same way the row was made, which is the one action a call
/// row has.
class ChatCallRow extends StatelessWidget {
  final CallLog log;
  final bool isCurrentUser;
  final VoidCallback? onCall;

  const ChatCallRow({
    super.key,
    required this.log,
    required this.isCurrentUser,
    this.onCall,
  });

  static String clock(Duration d) {
    final m = d.inMinutes;
    final s = d.inSeconds % 60;
    return '$m:${s < 10 ? '0' : ''}$s';
  }

  /// The row in one Arabic line, in the site's own wording: the kind, then how it ended. A call he
  /// placed that nobody answered reads «لم يتم الرد»; one that came to him reads «فائتة».
  String get label {
    final kind = tr(log.kind == CallKind.video ? 'Video call' : 'Voice call');
    switch (log.outcome) {
      case CallOutcome.answered:
        return '$kind · \u2066${clock(log.duration)}\u2069';
      case CallOutcome.declined:
        return '$kind · ${tr('Call declined')}';
      case CallOutcome.unanswered:
      case CallOutcome.cancelled:
        return log.outgoing ? '$kind · ${tr('No answer')}' : '$kind · ${tr('Missed call')}';
    }
  }

  bool get _badEnd => log.outcome == CallOutcome.unanswered && !log.outgoing ||
      log.outcome == CallOutcome.declined ||
      log.outcome == CallOutcome.cancelled;

  /* the words already say which way it went, so the mark only carries the kind; a call that came
     to him and went unanswered keeps the missed-call mark it wears everywhere else */
  IconData get _icon {
    if (log.outcome == CallOutcome.unanswered && !log.outgoing) return Icons.call_missed;
    return log.kind == CallKind.video ? Icons.videocam : Icons.call;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final background = isCurrentUser
        ? theme.colorScheme.primary.withValues(alpha: 0.10)
        : theme.colorScheme.surfaceContainerHighest;
    final foreground = isCurrentUser
        ? theme.colorScheme.primary
        : (_badEnd ? theme.colorScheme.error : theme.colorScheme.onSurface);
    return Align(
      alignment: isCurrentUser ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: Semantics(
          button: onCall != null,
          label: label,
          child: InkWell(
            key: const Key('chat_call_row'),
            onTap: onCall,
            borderRadius: BorderRadius.circular(18),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: background,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: foreground.withValues(alpha: 0.25)),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(_icon, size: 18, color: foreground),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    label,
                    key: const Key('chat_call_label'),
                    style: TextStyle(fontSize: 13.5, color: foreground, height: 1.3),
                  ),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
