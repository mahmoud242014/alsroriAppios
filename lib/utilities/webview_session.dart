import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// The account the developer portal's webview was last opened for.
const kPortalUserKey = 'developer_portal_user';

/// The controller of the last portal opened, kept so its cache and local storage can be cleared
/// after the screen is gone. The cookies live in the platform's own jar and are cleared without it.
WebViewController? lastPortalController;

/// Test seam: replaces the platform clearing. The real one drops the cookies, the cache and the
/// local storage the webview kept for alsrori.com.
@visibleForTesting
Future<void> Function() webViewSessionClearer = _clearReal;

Future<void> _clearReal() async {
  try {
    await WebViewCookieManager().clearCookies();
  } catch (_) {}
  final c = lastPortalController;
  if (c == null) return;
  try {
    await c.clearCache();
  } catch (_) {}
  try {
    await c.clearLocalStorage();
  } catch (_) {}
}

/// Drops the site session the webview kept.
///
/// The webview has a session of its own, separate from the app's: signing out or switching accounts
/// inside the app used to leave the old account's cookies in place, so the next person on the same
/// phone could open the previous account's portal. Called on every account change, and before the
/// portal opens for a different account than last time.
Future<void> clearWebViewSession() async {
  try {
    await webViewSessionClearer();
  } catch (_) {}
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(kPortalUserKey);
  } catch (_) {}
}

/// Binds the portal to the account in use: if the account changed since the last visit (or there
/// was no last visit), the old session is cleared before a new nonce is asked for.
Future<void> bindPortalToAccount(int? userId) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    final known = prefs.getString(kPortalUserKey);
    final now = '${userId ?? ''}';
    if (known != now) await clearWebViewSession();
    await prefs.setString(kPortalUserKey, now);
  } catch (_) {}
}
