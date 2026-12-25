import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/user_provider.dart';
import '../routes/router.gr.dart';
import 'accounts.dart';
import 'functions.dart';
import 'push/push_service.dart';

/// Signing out, the same way from every button that offers it.
///
/// The device is the part that must always succeed: a member who taps sign out leaves the session
/// on this phone whatever the network does. The server call that ends the token is best effort —
/// when it fails, the token stays valid until it expires, but the phone is signed out either way.
/// The old code returned early when the site did not answer 200, so a refused or failed request
/// left the button doing nothing at all, which is what he saw.
Future<void> signOutCurrentAccount(BuildContext context, WidgetRef ref) async {
  try {
    await sendAPIRequest('auth/signout', method: 'POST');
  } catch (_) {
    /* best effort: the phone signs out below whatever the server said */
  }
  try {
    await pushService.signOut();
  } catch (_) {
    /* the phone can still stop its own notifications later */
  }

  AccountSession? left;
  final id = accountIdOf(ref.read(userProvider));
  if (id == null) {
    await clearAccounts();
  } else {
    left = await removeAccount(id);
  }
  if (!context.mounted) return;
  if (left == null) {
    context.router.replaceAll([const SignInRoute()]);
  } else {
    ref.read(userProvider.notifier).set(left.user);
    goHome(ref, context: context);
  }
}
