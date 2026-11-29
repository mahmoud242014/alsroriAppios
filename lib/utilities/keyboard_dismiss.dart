import 'package:flutter/material.dart';

/// Closes the on-screen keyboard when a full page is pushed, popped, replaced or removed.
/// Without it a focused text field in a page that stays alive under the new route (tabs, shell,
/// pages below the top of the stack) keeps the keyboard open on the next screen.
/// Only [PageRoute]s count: a dialog or bottom sheet over a field must not take the focus away.
/// Unfocusing never clears a controller, so typed drafts stay. A page that autofocuses its own
/// field on open is not affected: its focus is requested after the route is pushed.
class KeyboardDismissObserver extends NavigatorObserver {
  static void dismiss() => FocusManager.instance.primaryFocus?.unfocus();

  void _maybe(Route<dynamic>? a, [Route<dynamic>? _]) {
    if (a is PageRoute) dismiss();
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _maybe(route);
  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _maybe(route);
  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _maybe(route);
  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) =>
      _maybe(newRoute);
}

/// Called from the shell's bottom bar builder on every build. When the active tab changed, the
/// old tab stays alive under the new one, so its focused field would keep the keyboard open.
/// The unfocus runs after the frame, never inside a build. Controllers are not touched.
void dismissKeyboardOnTabChange(int? previous, int current) {
  if (previous != null && previous != current) {
    WidgetsBinding.instance
        .addPostFrameCallback((_) => KeyboardDismissObserver.dismiss());
  }
}
