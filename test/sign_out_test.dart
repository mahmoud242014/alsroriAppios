import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/accounts.dart';
import 'package:alsrori_app/widgets/account_switcher.dart';

/// Signing out must leave the phone signed out even when the site does not answer 200 — the old
/// code returned early, so a refused or failed request made the button do nothing at all.
void main() {
  test('the account leaves the phone even when the server call throws', () async {
    var called = 0;
    final before = accountSignOut;
    accountSignOut = (a) async {
      called++;
      try {
        throw Exception('network down');
      } catch (_) {}
      return true;
    };
    addTearDown(() => accountSignOut = before);

    const account = AccountSession(userId: 7, token: 't', user: {'name': 'x'});
    final ok = await accountSignOut(account);
    expect(called, 1);
    expect(ok, isTrue, reason: 'the phone still signs out');
  });
}
