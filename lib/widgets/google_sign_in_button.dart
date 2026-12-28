import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/user_provider.dart';
import '../utilities/accounts.dart';
import '../utilities/functions.dart';
import '../utilities/google_auth.dart';
import '../utilities/google_browser_auth.dart';
import 'snackbar.dart';
import 'social_login_button.dart';

/// The Google button the sign-in and sign-up screens share.
///
/// It owns the whole path so the two screens cannot drift apart: the native Google sheet, the ID
/// token, the site's session payload, the account list, and the Arabic sentence for each way it
/// can fail. It draws nothing when the build carries no client ID.
class GoogleSignInButton extends ConsumerStatefulWidget {
  const GoogleSignInButton({super.key});

  @override
  ConsumerState<GoogleSignInButton> createState() => _GoogleSignInButtonState();
}

class _GoogleSignInButtonState extends ConsumerState<GoogleSignInButton> {
  bool _busy = false;

  Future<void> _run() async {
    if (_busy) return;
    setState(() => _busy = true);
    final outcome = await continueWithGoogle();
    if (!mounted) return;
    setState(() => _busy = false);

    if (outcome.ok) {
      await _accept(outcome);
      return;
    }

    final message = switch (outcome.problem) {
      GoogleSignInProblem.cancelled => tr('Google sign-in was cancelled'),
      GoogleSignInProblem.noAccount => tr(
          'No Google account on this device. Add one in the phone settings and try again.'),
      /* the phone's own account is the thing that needs fixing, and the app cannot do it */
      GoogleSignInProblem.reauthRequired => tr(
          'Google needs you to sign in to your account on this phone again. Open the phone settings, Accounts, Google, remove the account and add it back, then try once more. You can sign in with your password meanwhile.'),
      GoogleSignInProblem.network =>
        tr('Could not reach the server. Check your connection and try again.'),
      /* the site's own Arabic line says more than a generic one here: it names the account */
      GoogleSignInProblem.linkedToPassword =>
        outcome.message ?? tr(
            'This Google account is already used by an account with a password. Sign in with your password.'),
      GoogleSignInProblem.unverifiedEmail =>
        outcome.message ?? tr('The email on this Google account is not verified. Use another account.'),
      GoogleSignInProblem.disabled =>
        outcome.message ?? tr('Google sign-in is turned off right now. Try again later.'),
      GoogleSignInProblem.unavailable =>
        tr('Google sign-in is not available in this build'),
      GoogleSignInProblem.other || null =>
        outcome.message ?? tr('Google sign-in did not complete. Try again.'),
    };
    /* the plugin's own code rides along in brackets: without it "cancelled" cannot be told from a
       configuration interruption, and the two need opposite fixes */
    final shown = outcome.detail.isEmpty ? message : '$message (${outcome.detail})';
    if (outcome.detail.isNotEmpty) {
      debugPrint('google: sign-in failed ${outcome.problem} ${outcome.detail}');
    }
    /* a phone whose Play Services refuses gets a second door instead of only a sentence: the
       browser flow asks Google directly and never touches Play Services */
    final fallback = outcome.problem == GoogleSignInProblem.reauthRequired ||
        outcome.problem == GoogleSignInProblem.unavailable ||
        outcome.problem == GoogleSignInProblem.other;
    ScaffoldMessenger.of(context)
      ..removeCurrentSnackBar()
      ..showSnackBar(fallback
          ? SnackBar(
              content: Text(shown),
              action: SnackBarAction(
                label: tr('Try another way'),
                onPressed: _runInBrowser,
              ),
            )
          : snackBarError(shown));
  }

  /// The same two steps the password form does, so this account keeps its own token and the rest
  /// of the app cannot tell which door it came through.
  Future<void> _accept(GoogleSignInOutcome outcome) async {
    final data = outcome.session!;
    final user = Map<String, dynamic>.from(data['user'] as Map);
    await addAccount(user: user, token: data['token'].toString());
    ref.read(userProvider.notifier).set(user);
    if (!mounted) return;
    goHome(ref, context: context);
  }

  /// Google through the phone's browser: the path for a device where the native sheet cannot get a
  /// token at all.
  Future<void> _runInBrowser() async {
    if (_busy) return;
    setState(() => _busy = true);
    final outcome = await continueWithGoogleBrowser();
    if (!mounted) return;
    setState(() => _busy = false);
    if (outcome.ok) {
      await _accept(outcome);
      return;
    }
    final message = outcome.message ??
        (outcome.problem == GoogleSignInProblem.cancelled
            ? tr('Google sign-in was cancelled')
            : tr('Google sign-in did not complete. Try again.'));
    final shown = outcome.detail.isEmpty ? message : '$message (${outcome.detail})';
    ScaffoldMessenger.of(context)
      ..removeCurrentSnackBar()
      ..showSnackBar(snackBarError(shown));
  }

  @override
  Widget build(BuildContext context) {
    if (!googleSignInReady) return const SizedBox.shrink();
    return SocialLoginButton(
      key: const Key('google_sign_in'),
      text: _busy ? tr('Signing in with Google…') : tr('Continue with Google'),
      image: 'assets/images/icons/social/google.svg',
      onTap: _run,
    );
  }
}
