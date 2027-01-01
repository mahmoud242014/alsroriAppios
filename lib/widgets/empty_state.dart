import 'package:flutter/material.dart';

import '../common/app_tokens.dart';

/// One empty state for every list in the app.
///
/// Each screen used to write its own: a bare sentence in the middle of a page here, a sentence
/// pushed down 100 pixels there. Same icon size, same gap, same two lines everywhere, so a list
/// with nothing in it reads as the same product as the list beside it.
class EmptyState extends StatelessWidget {
  /// The mark at the top: a line drawing of what is missing, not a picture.
  final IconData icon;

  /// What is missing, in one short sentence.
  final String title;

  /// One line under it that says what to do about it, when there is something to say.
  final String? hint;

  /// An action under the lines, when the screen has one to offer.
  final Widget? action;

  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.hint,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 44, color: t.textSecondary),
            const SizedBox(height: 12),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 16, fontWeight: FontWeight.w600, color: t.textPrimary),
            ),
            if (hint != null) ...[
              const SizedBox(height: 6),
              Text(
                hint!,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, height: 1.35, color: t.textSecondary),
              ),
            ],
            if (action != null) ...[const SizedBox(height: 12), action!],
          ],
        ),
      ),
    );
  }
}
