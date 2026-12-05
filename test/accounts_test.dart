import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/utilities/accounts.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('a sign-in is stored, made active and mirrored to the token key', () async {
    await addAccount(user: {'user_id': 7, 'user_name': 'mahmoud'}, token: 'tok-a');

    final accounts = await readAccounts();
    expect(accounts.map((a) => a.userId), [7]);
    expect(accounts.single.label, 'mahmoud');

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(kTokenKey), 'tok-a');
    expect(prefs.getInt(kActiveAccountKey), 7);
    expect((await activeAccount())!.token, 'tok-a');
  });

  test('a second sign-in keeps the first account and becomes the one in use', () async {
    await addAccount(user: {'user_id': 7, 'user_name': 'mahmoud'}, token: 'tok-a');
    await addAccount(user: {'user_id': 9, 'user_name': 'sara'}, token: 'tok-b');

    final accounts = await readAccounts();
    expect(accounts.map((a) => a.userId), [7, 9]);
    expect(accounts.map((a) => a.token), ['tok-a', 'tok-b']);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(kTokenKey), 'tok-b');
    expect((await activeAccount())!.userId, 9);
  });

  test('signing in again with a stored account replaces it instead of duplicating', () async {
    await addAccount(user: {'user_id': 7, 'user_name': 'mahmoud'}, token: 'tok-a');
    await addAccount(user: {'user_id': 7, 'user_name': 'mahmoud ali'}, token: 'tok-a2');

    final accounts = await readAccounts();
    expect(accounts.length, 1);
    expect(accounts.single.token, 'tok-a2');
    expect(accounts.single.label, 'mahmoud ali');
    expect((await SharedPreferences.getInstance()).getString(kTokenKey), 'tok-a2');
  });

  test('switching accounts puts the other token back in front of requests', () async {
    await addAccount(user: {'user_id': 7, 'user_name': 'mahmoud'}, token: 'tok-a');
    await addAccount(user: {'user_id': 9, 'user_name': 'sara'}, token: 'tok-b');

    final switched = await switchAccount(7);
    expect(switched!.token, 'tok-a');
    expect((await SharedPreferences.getInstance()).getString(kTokenKey), 'tok-a');
    expect((await activeAccount())!.userId, 7);
    expect((await readAccounts()).length, 2);
  });

  test('switching to an account that is not stored changes nothing', () async {
    await addAccount(user: {'user_id': 7, 'user_name': 'mahmoud'}, token: 'tok-a');

    expect(await switchAccount(42), isNull);
    expect((await SharedPreferences.getInstance()).getString(kTokenKey), 'tok-a');
  });

  test('removing another account leaves the one in use alone', () async {
    await addAccount(user: {'user_id': 7, 'user_name': 'mahmoud'}, token: 'tok-a');
    await addAccount(user: {'user_id': 9, 'user_name': 'sara'}, token: 'tok-b');

    final left = await removeAccount(7);
    expect(left!.userId, 9);
    expect((await SharedPreferences.getInstance()).getString(kTokenKey), 'tok-b');
    expect((await readAccounts()).map((a) => a.userId), [9]);
  });

  test('removing the account in use hands over to the one that is left', () async {
    await addAccount(user: {'user_id': 7, 'user_name': 'mahmoud'}, token: 'tok-a');
    await addAccount(user: {'user_id': 9, 'user_name': 'sara'}, token: 'tok-b');

    final left = await removeAccount(9);
    expect(left!.userId, 7);
    expect((await SharedPreferences.getInstance()).getString(kTokenKey), 'tok-a');
    expect((await activeAccount())!.userId, 7);
  });

  test('removing the last account signs the app out', () async {
    await addAccount(user: {'user_id': 7, 'user_name': 'mahmoud'}, token: 'tok-a');

    expect(await removeAccount(7), isNull);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(kTokenKey), isNull);
    expect(prefs.getInt(kActiveAccountKey), isNull);
    expect(await readAccounts(), isEmpty);
    expect(await activeAccount(), isNull);
  });

  test('a damaged stored list reads as no accounts instead of throwing', () async {
    SharedPreferences.setMockInitialValues({kAccountsKey: 'not json at all'});
    expect(await readAccounts(), isEmpty);
    expect(await activeAccount(), isNull);

    SharedPreferences.setMockInitialValues({kAccountsKey: jsonEncode([{'user_id': 3}, 'junk'])});
    expect(await readAccounts(), isEmpty);
  });

  test('a payload the site sends with a string id or no id at all is handled', () async {
    await addAccount(user: {'user_id': '11', 'first_name': 'Nour'}, token: 'tok-c');
    expect((await readAccounts()).single.userId, 11);
    expect((await readAccounts()).single.label, 'Nour');

    expect(
      () => addAccount(user: {'user_name': 'nobody'}, token: 'tok-d'),
      throwsArgumentError,
    );
  });

  test('the avatar is kept only when the site sent a web picture', () async {
    final withPicture = AccountSession(
      userId: 1,
      token: 't',
      user: {'picture': 'https://alsrori.com/files/a.jpg'},
    );
    final withPath = AccountSession(userId: 2, token: 't', user: {'picture': 'files/a.jpg'});
    expect(withPicture.picture, 'https://alsrori.com/files/a.jpg');
    expect(withPath.picture, isNull);
  });
}
