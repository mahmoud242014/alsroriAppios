import 'package:easy_localization/src/localization.dart';
import 'package:easy_localization/src/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/providers/user_provider.dart';
import 'package:alsrori_app/utilities/accounts.dart';
import 'package:alsrori_app/widgets/account_switcher.dart';

class _FakeUser extends UserNotifier {
  @override
  Map<String, dynamic> build() => {};
}

Future<void> pumpSheet(WidgetTester t, Widget sheet) async {
  await t.pumpWidget(
    ProviderScope(
      overrides: [userProvider.overrideWith(_FakeUser.new)],
      child: MaterialApp(home: Scaffold(body: sheet)),
    ),
  );
  await t.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    await Localization.load(
      const Locale('en', 'US'),
      translations: Translations({
        'en_US': {
          'Accounts': 'Accounts',
          'Signed in': 'Signed in',
          'Sign out': 'Sign out',
          'Add account': 'Add account',
          'No account is signed in': 'No account is signed in',
          'Could not sign this account out': 'Could not sign this account out',
        },
      }),
    );
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await addAccount(user: {'user_id': 7, 'user_name': 'mahmoud'}, token: 'tok-a');
    await addAccount(user: {'user_id': 9, 'user_name': 'sara'}, token: 'tok-b');
    accountSignOut = (account) async => true;
  });

  testWidgets('the sheet lists every account and marks the one in use', (t) async {
    await pumpSheet(t, AccountSwitcherSheet(onAddAccount: () {}));

    expect(find.byKey(const Key('account_7')), findsOneWidget);
    expect(find.byKey(const Key('account_9')), findsOneWidget);
    expect(find.text('mahmoud'), findsOneWidget);
    expect(find.text('sara'), findsOneWidget);
    expect(find.byKey(const Key('account_active_check')), findsOneWidget);
    expect(find.byKey(const Key('add_account')), findsOneWidget);
  });

  testWidgets('tapping another account switches to it', (t) async {
    AccountSession? switched;
    await pumpSheet(t, AccountSwitcherSheet(onSwitched: (a) => switched = a));

    await t.tap(find.byKey(const Key('account_7')));
    await t.pumpAndSettle();

    expect(switched?.userId, 7);
    expect((await activeAccount())!.userId, 7);
    expect((await SharedPreferences.getInstance()).getString(kTokenKey), 'tok-a');
    expect(find.byKey(const Key('account_active_check')), findsOneWidget);
  });

  testWidgets('signing out the account in use hands over to the one left', (t) async {
    AccountSession? left;
    var called = 0;
    accountSignOut = (account) async {
      called++;
      return account.userId == 9;
    };
    await pumpSheet(t, AccountSwitcherSheet(onSignedOut: (a) => left = a));

    await t.tap(find.byKey(const Key('account_signout_9')));
    await t.pumpAndSettle();

    expect(called, 1);
    expect(left?.userId, 7);
    expect(find.byKey(const Key('account_9')), findsNothing);
    expect(find.byKey(const Key('account_7')), findsOneWidget);
    expect((await SharedPreferences.getInstance()).getString(kTokenKey), 'tok-a');
  });

  testWidgets('a sign-out the server refuses keeps the account and says so', (t) async {
    var left = false;
    accountSignOut = (account) async => false;
    await pumpSheet(t, AccountSwitcherSheet(onSignedOut: (_) => left = true));

    await t.tap(find.byKey(const Key('account_signout_7')));
    await t.pumpAndSettle();

    expect(left, isFalse);
    expect(find.byKey(const Key('account_7')), findsOneWidget);
    expect(find.text('Could not sign this account out'), findsOneWidget);
    expect((await readAccounts()).length, 2);
  });

  testWidgets('Add account opens the sign-in flow', (t) async {
    var opened = 0;
    await pumpSheet(t, AccountSwitcherSheet(onAddAccount: () => opened++));

    await t.tap(find.byKey(const Key('add_account')));
    await t.pumpAndSettle();

    expect(opened, 1);
  });

  testWidgets('with nothing stored the sheet says so', (t) async {
    SharedPreferences.setMockInitialValues({});
    await pumpSheet(t, AccountSwitcherSheet(onAddAccount: () {}));

    expect(find.byKey(const Key('accounts_empty')), findsOneWidget);
    expect(find.byKey(const Key('add_account')), findsOneWidget);
  });

  testWidgets('an add-account row is not drawn when it has nothing to open', (t) async {
    await pumpSheet(t, const AccountSwitcherSheet());

    expect(find.byKey(const Key('account_7')), findsOneWidget);
    expect(find.byKey(const Key('add_account')), findsNothing);
  });
}
