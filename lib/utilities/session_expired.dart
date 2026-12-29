import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/user_provider.dart';
import '../routes/router.dart' show appRouterRef;
import '../routes/router.gr.dart';
import 'accounts.dart';

/// The phone's session is over, and the app says so by going back to sign-in.
///
/// A 401 on a request that carries `x-auth-token` means the site no longer knows this token: it was
/// signed out on another device, it expired, or it was revoked. Without this the member sits on a
/// screen where every action fails and nothing explains why.
///
/// It is deliberately narrow. Only a 401 whose own body says the member is not signed in counts
/// ([saysNotSignedIn]), and the sign-in call is never one of them: it answers 401 for a wrong
/// password, which is not an ended session. A 401 that means "you may not touch this item" is left
/// to the screen that asked.
bool _ending = false;

/// Whether an answer is the site saying "you are not signed in".
///
/// The site's wording is `أنت غير مسجل الدخول`; the English forms are accepted too so a translated
/// deployment is not read as a permission refusal. Anything else is not an ended session.
bool saysNotSignedIn(int? statusCode, dynamic body) {
  if (statusCode != 401) return false;
  final said = body is Map ? '${body['message'] ?? ''}'.toLowerCase() : '';
  if (said.isEmpty) return false;
  return said.contains('غير مسجل') ||
      said.contains('not signed in') ||
      said.contains('not logged') ||
      said.contains('unauthenticated');
}

/// Ends the local session and returns to sign-in, once, whatever else is in flight.
Future<void> endExpiredSession() async {
  if (_ending) return;
  _ending = true;
  try {
    await clearAccounts();
    final router = appRouterRef;
    final ctx = router?.navigatorKey.currentContext;
    if (ctx != null && ctx.mounted) {
      try {
        ProviderScope.containerOf(ctx, listen: false)
            .read(userProvider.notifier)
            .set(<String, dynamic>{});
      } catch (_) {
        /* the container is gone: clearing the token above already ended the session */
      }
    }
    router?.replaceAll([const SignInRoute()]);
  } finally {
    _ending = false;
  }
}
