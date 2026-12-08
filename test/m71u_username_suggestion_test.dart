import 'package:easy_localization/src/localization.dart';
import 'package:easy_localization/src/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/providers/system_provider.dart';
import 'package:alsrori_app/screens/sign_up/components/sign_up_form.dart';
import 'package:alsrori_app/utilities/username_suggestion.dart';

const _strings = {
  'First Name': 'First Name',
  'Last Name': 'Last Name',
  'Username': 'Username',
  'Email': 'Email',
  'Phone number': 'Phone number',
  'Password': 'Password',
  'Sign Up': 'Sign Up',
  'Country': 'Country',
};

Future<void> pumpSignUp(WidgetTester t) async {
  t.view.physicalSize = const Size(420, 2600);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
  await Localization.load(
    const Locale('en', 'US'),
    translations: Translations({'en_US': _strings}),
  );
  await t.pumpWidget(ProviderScope(
    overrides: [systemProvider.overrideWithValue(const {})],
    child: const MaterialApp(home: Scaffold(body: SingleChildScrollView(child: SignUpForm()))),
  ));
  for (var i = 0; i < 20; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await t.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('the name becomes something a username can hold', () {
    expect(usernamePart('Mahmoud'), 'mahmoud');
    expect(usernamePart('  Ali '), 'ali');
    expect(usernamePart('Al-Sayed'), 'alsayed');
    expect(usernamePart('O\'Neil'), 'oneil');
    expect(usernamePart('محمود'), '');
    expect(usernameBase('Mahmoud', 'Ali'), 'mahmoudali');
    expect(usernameBase('Mahmoud', ''), 'mahmoud');
    final arabic = usernameBase('محمود', 'علي');
    expect(arabic.startsWith('user'), isTrue,
        reason: 'a name with no latin letters still needs a usable start');
    expect(arabic.length, greaterThan(6));
  });

  test('the candidates go plain, numbered, then digits', () {
    final c = usernameCandidates('Mahmoud', 'Ali', seed: 97);
    expect(c.first, 'mahmoudali');
    expect(c[1], 'mahmoudali1');
    expect(c[2], 'mahmoudali2');
    expect(c.last, 'mahmoudali97');
  });

  test('the next candidate follows the one that was refused', () {
    final c = ['a', 'b', 'c'];
    expect(nextUsernameCandidate(c, 'a'), 'b');
    expect(nextUsernameCandidate(c, 'c'), isNull);
    expect(nextUsernameCandidate(c, 'zzz'), 'a');
  });

  test('only a taken-name answer counts as one', () {
    expect(usernameTakenMessage('This username is already taken'), isTrue);
    expect(usernameTakenMessage('Username already exists'), isTrue);
    expect(usernameTakenMessage('اسم المستخدم مستخدم بالفعل'), isTrue);
    expect(usernameTakenMessage('Invalid email address'), isFalse);
    expect(usernameTakenMessage('Invalid password'), isFalse);
    expect(usernameTakenMessage(null), isFalse);
  });

  testWidgets('the name fills the username until the person writes their own', (t) async {
    await pumpSignUp(t);
    await t.enterText(find.byKey(const Key('signup_first_name')), 'Mahmoud');
    await t.pump(const Duration(milliseconds: 60));
    await t.enterText(find.byKey(const Key('signup_last_name')), 'Ali');
    /* the suggestion waits for a typing pause, then for the site's answer */
    await t.pump(const Duration(milliseconds: 600));
    await t.pump(const Duration(milliseconds: 200));

    final field = find.byKey(const Key('signup_username'));
    expect(t.widget<TextFormField>(field).controller?.text, 'mahmoudali',
        reason: 'the suggestion is there before anything is touched');

    await t.enterText(field, 'mahmoud_ali_2001');
    await t.pump(const Duration(milliseconds: 60));
    await t.enterText(find.byKey(const Key('signup_last_name')), 'Ali Hassan');
    await t.pump(const Duration(milliseconds: 600));
    expect(t.widget<TextFormField>(field).controller?.text, 'mahmoud_ali_2001',
        reason: 'their own username is never replaced by a suggestion');
    await t.pumpWidget(const SizedBox());
  });
}
