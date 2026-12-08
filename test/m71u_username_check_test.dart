import 'package:easy_localization/src/localization.dart';
import 'package:easy_localization/src/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/providers/system_provider.dart';
import 'package:alsrori_app/screens/sign_up/components/sign_up_form.dart';
import 'package:alsrori_app/utilities/username_check.dart';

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
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    usernameCheck = (name) async => const UsernameCheckResult(UsernameVerdict.unknown);
  });

  test('only an available:true answer is a free name', () {
    expect(readUsernameCheck(200, '{"ok":true,"username":"x","valid":true,"available":true,"reason":"available"}').verdict,
        UsernameVerdict.available);
    expect(readUsernameCheck(200, '{"ok":true,"username":"mahmoudali","valid":true,"available":false,"reason":"taken"}').verdict,
        UsernameVerdict.taken);
    expect(readUsernameCheck(200, '{"ok":true,"username":"admin","valid":true,"available":false,"reason":"reserved"}').reason,
        'reserved');
    expect(readUsernameCheck(200, '{"ok":true,"username":"ab","valid":false,"available":false,"reason":"invalid"}').verdict,
        UsernameVerdict.unknown);
    expect(readUsernameCheck(400, '{"ok":false,"error":"invalid_username"}').verdict, UsernameVerdict.unknown);
    final limited = readUsernameCheck(429, '{"ok":false,"error":"rate_limited","retry_after":43}');
    expect(limited.verdict, UsernameVerdict.unknown);
    expect(limited.retryAfter, 43, reason: 'a rate limit says how long to stay away');
    expect(readUsernameCheck(500, 'oops').verdict, UsernameVerdict.unknown);
  });

  test('the first free candidate wins, and a failed check stops the walk', () async {
    final asked = <String>[];
    final picked = await firstAvailableUsername(['mahmoudali', 'mahmoudali1', 'mahmoudali2'], (name) async {
      asked.add(name);
      return name == 'mahmoudali1'
          ? const UsernameCheckResult(UsernameVerdict.available)
          : const UsernameCheckResult(UsernameVerdict.taken);
    });
    expect(picked, 'mahmoudali1');
    expect(asked, ['mahmoudali', 'mahmoudali1']);

    final stopped = await firstAvailableUsername(['a', 'b', 'c'], (name) async {
      if (name == 'a') return const UsernameCheckResult(UsernameVerdict.taken);
      return const UsernameCheckResult(UsernameVerdict.unknown);
    });
    expect(stopped, 'b', reason: 'an unusable answer leaves the name where it is');
  });

  testWidgets('a taken suggestion is replaced by the first free one', (t) async {
    usernameCheck = (name) async => name == 'mahmoudali'
        ? const UsernameCheckResult(UsernameVerdict.taken, reason: 'taken')
        : const UsernameCheckResult(UsernameVerdict.available);
    await pumpSignUp(t);

    await t.enterText(find.byKey(const Key('signup_first_name')), 'Mahmoud');
    await t.pump(const Duration(milliseconds: 60));
    await t.enterText(find.byKey(const Key('signup_last_name')), 'Ali');
    await t.pump(const Duration(milliseconds: 600));
    await t.pump(const Duration(milliseconds: 200));

    final field = find.byKey(const Key('signup_username'));
    expect(t.widget<TextFormField>(field).controller?.text, 'mahmoudali1',
        reason: 'the site said the plain name is taken, so the numbered one is offered');
    expect(find.text('This name is free on the site, you can change it'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
}
