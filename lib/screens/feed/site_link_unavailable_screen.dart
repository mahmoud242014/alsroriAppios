import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

/// What a link opens when it points at something the app has no screen for.
///
/// Same shape as the card an unplaced notification lands on, and for the same reason: the person
/// tapped something, so the app answers instead of doing nothing. It shows the address, so the
/// missing screens stay visible instead of turning into a dead tap, and it never sends the address
/// to the browser or a web view.
class SiteLinkUnavailableScreen extends StatelessWidget {
  /// The address that was tapped, shown as it was.
  final String url;
  const SiteLinkUnavailableScreen({super.key, required this.url});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(tr('Link'))),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.link_off, size: 44, color: theme.colorScheme.outline),
            const SizedBox(height: 14),
            Text(tr('This link cannot be opened in the app yet.'), textAlign: TextAlign.center),
            if (url.isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(url,
                    key: const ValueKey('site-link-address'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
              ),
            ],
            const SizedBox(height: 18),
            FilledButton(
              key: const ValueKey('site-link-close'),
              onPressed: () => Navigator.of(context).maybePop(),
              child: Text(tr('Close')),
            ),
          ]),
        ),
      ),
    );
  }
}
