import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

/// What a notification opens when nothing in the app can show it yet.
///
/// The site writes notifications with a free-form action string, so the set it can send is wider
/// than the screens the app has. This screen exists so one of those never lands on the website's
/// page, and never disappears silently either: it names the action, so the missing screens stay
/// visible instead of turning into an empty tap.
class UnsupportedNotificationScreen extends StatelessWidget {
  /// The site's own action string, kept verbatim so it can be read off the phone.
  final String action;
  const UnsupportedNotificationScreen({super.key, required this.action});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(tr('Notification'))),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.inbox_outlined, size: 44, color: theme.colorScheme.outline),
            const SizedBox(height: 14),
            Text(tr('This notification is not in the app yet.'), textAlign: TextAlign.center),
            if (action.isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(action,
                    key: const ValueKey('unsupported-action'),
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
              ),
            ],
            const SizedBox(height: 18),
            FilledButton(
              key: const ValueKey('unsupported-close'),
              onPressed: () => Navigator.of(context).maybePop(),
              child: Text(tr('Close')),
            ),
          ]),
        ),
      ),
    );
  }
}
