import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

/// How many wrong passwords are left before the site locks the account out.
///
/// The site counts wrong passwords and starts a 10-minute lockout after the fifth one; a successful
/// sign-in resets the count, and empty fields or an unknown account never touch it. This line only
/// warns while there are tries left, so the lockout itself is never a surprise.
class SignInAttemptsHint extends StatelessWidget {
  const SignInAttemptsHint({super.key, required this.triesLeft});

  /// Wrong passwords still allowed before the lockout. Zero or less hides the line.
  final int triesLeft;

  @override
  Widget build(BuildContext context) {
    if (triesLeft <= 0) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        key: const Key('signin_attempts_hint'),
        children: [
          Icon(Icons.info_outline, size: 16, color: theme.colorScheme.error),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              '${tr('Wrong password. Tries left before a 10 minute lockout')}: $triesLeft',
              key: const Key('signin_attempts_left'),
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error),
            ),
          ),
        ],
      ),
    );
  }
}
