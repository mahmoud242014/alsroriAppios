import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/identity_provider.dart';
import '../providers/user_provider.dart';
import '../routes/router.gr.dart';
import 'accounts.dart';
import 'functions.dart';
import 'push/push_service.dart';

/// Signing out, the same way from every button that offers it.
///
/// Two things have to hold, and the first version of this file got the second one wrong:
///
/// 1. The phone leaves the session whatever the network does. The server call that ends the token is
///    best effort; the account, its token and its notifications go either way.
/// 2. The screen actually changes. The drawer pops itself before it calls this, which unmounts the
///    context it passed in, and a `context.mounted` guard then returned before navigating — the
///    token was gone but the member stayed looking at the same screen. So the router, the notifier
///    and the account id are taken up front, before any await and before anything is popped, and
///    the navigation goes through the router, which outlives the widget.
Future<void> signOutCurrentAccount(BuildContext context, WidgetRef ref) async {
  final router = context.router;
  final notifier = ref.read(userProvider.notifier);
  /* the page this account was speaking as belongs to the session that is ending */
  final identity = ref.read(activeIdentityProvider.notifier);
  final id = accountIdOf(ref.read(userProvider));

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

  await identity.clear();
  AccountSession? left;
  if (id == null) {
    await clearAccounts();
  } else {
    left = await removeAccount(id);
  }

  if (left == null) {
    /* nothing is left on this phone: the session in memory goes too, so no screen can still draw
       the member who just left */
    notifier.set(<String, dynamic>{});
    router.replaceAll([const SignInRoute()]);
  } else {
    notifier.set(left.user);
    final ctx = router.navigatorKey.currentContext;
    if (ctx != null) goHome(ref, context: ctx);
  }
}
