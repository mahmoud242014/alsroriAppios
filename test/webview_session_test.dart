import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/utilities/accounts.dart';
import 'package:alsrori_app/utilities/webview_session.dart';

/// The developer portal's webview keeps a site session of its own. It must not outlive the account
/// that opened it: signing out, switching accounts, or opening the portal as somebody else all drop
/// the cookies, the cache and the local storage before anything new is asked for.
void main() {
  late int cleared;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    cleared = 0;
    webViewSessionClearer = () async => cleared++;
    await addAccount(user: {'user_id': 7, 'user_name': 'mahmoud'}, token: 'tok-a');
    await addAccount(user: {'user_id': 9, 'user_name': 'sara'}, token: 'tok-b');
    cleared = 0; /* the two sign-ins above are setup, not the case under test */
  });

  tearDown(() {
    webViewSessionClearer = () async {};
  });

  test('switching accounts drops the webview session', () async {
    await switchAccount(7);
    expect(cleared, 1);
  });

  test('signing an account out drops the webview session', () async {
    await removeAccount(9);
    expect(cleared, 1, reason: 'the account that left must not leave its portal open');
  });

  test('signing out of everything drops the webview session', () async {
    await clearAccounts();
    expect(cleared, 1);
  });

  test('signing a different account in drops the webview session', () async {
    await addAccount(user: {'user_id': 11, 'user_name': 'omar'}, token: 'tok-c');
    expect(cleared, 1);
  });

  test('the portal is bound to the account in use', () async {
    await bindPortalToAccount(7);
    expect(cleared, 1, reason: 'the first visit clears whatever an earlier build left behind');
    await bindPortalToAccount(7);
    expect(cleared, 1, reason: 'the same account keeps its session');
    await bindPortalToAccount(9);
    expect(cleared, 2, reason: 'a different account must not see the first one’s portal');
  });

  test('clearing the session forgets the account it was opened for', () async {
    await bindPortalToAccount(7);
    await clearWebViewSession();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(kPortalUserKey), isNull);
  });
}
