import 'package:easy_localization/src/localization.dart';
import 'package:easy_localization/src/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/screens/sign_in/components/sign_in_form.dart';
import 'package:alsrori_app/utilities/phone_number.dart';

const _strings = {
  'Email or Username': 'Email or Username',
  'Enter valid email or username': 'Enter valid email or username',
  'Password': 'Password',
  'Enter valid password': 'Enter valid password',
  'Forgotten password?': 'Forgotten password?',
  'Sign In': 'Sign In',
  'Try again in': 'Try again in',
  'Account': 'Account',
  'Phone': 'Phone',
  'Phone number': 'Phone number',
  'Country code': 'Country code',
  'Enter a valid phone number': 'Enter a valid phone number',
  'Wrong password. Tries left before a 10 minute lockout':
      'Wrong password. Tries left before a 10 minute lockout',
};

const wrongPassword = 'Please re-enter your password, The password you entered is incorrect';

Future<void> pumpForm(WidgetTester t) async {
  await Localization.load(
    const Locale('en', 'US'),
    translations: Translations({'en_US': _strings}),
  );
  await t.pumpWidget(const ProviderScope(
    child: MaterialApp(home: Scaffold(body: SingleChildScrollView(child: SignInForm()))),
  ));
  await t.pump();
}

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 4; i++) {
    await t.pump(const Duration(milliseconds: 30));
  }
}

/* the phone path is its own path: the site refuses a number that matches no account
   instead of trying it as a username, so the app must send the phone fields and stop */
void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    signInDeviceInfo = () async => {'name': 'test device', 'systemVersion': '1.0'};
  });

  group('the number the site is given', () {
    test('a national number loses its leading zero and keeps the code separate', () {
      expect(nationalDigits('01012345678', dialCode: '+20'), '1012345678');
      expect(e164('+20', '01012345678'), '+201012345678');
    });

    test('a number typed with its own country code does not carry it twice', () {
      expect(nationalDigits('+20 101 234 5678', dialCode: '+20'), '1012345678');
      expect(nationalDigits('00201012345678', dialCode: '+20'), '1012345678');
    });

    test('a dial code the user changed is the one that is kept', () {
      expect(nationalDigits('0501234567', dialCode: '+971'), '501234567');
      expect(e164('+971', '0501234567'), '+971501234567');
    });

    test('spaces, dashes and an empty field', () {
      expect(nationalDigits('010 1234 5678', dialCode: '+20'), '1012345678');
      expect(nationalDigits('010-1234-5678', dialCode: '+20'), '1012345678');
      expect(nationalDigits('', dialCode: '+20'), '');
    });

    test('an email or a username is not a phone number', () {
      expect(looksLikePhone('mahmoud@example.com'), isFalse);
      expect(looksLikePhone('mahmoud'), isFalse);
      expect(looksLikePhone('01012345678'), isTrue);
    });
  });

  testWidgets('the phone path sends the phone fields and no username', (t) async {
    final sent = <Map<String, dynamic>>[];
    signInRequest = (path, body) async {
      sent.add(body);
      return {
        'statusCode': 400,
        'body': {'status': 'error', 'message': wrongPassword, 'code': 'invalid_credentials'},
      };
    };
    await pumpForm(t);

    await t.tap(find.byKey(const Key('signin_mode_phone')));
    await settle(t);
    expect(find.byKey(const Key('signin_phone')), findsOneWidget);
    expect(find.byKey(const Key('signin_dial_code')), findsOneWidget);

    await t.enterText(find.byKey(const Key('signin_phone')), '01012345678');
    await t.enterText(find.byType(TextFormField).last, 'secret');
    await t.tap(find.byKey(const Key('signin_submit')));
    await settle(t);

    expect(sent, hasLength(1));
    expect(sent.single['phone_number'], '1012345678');
    expect(sent.single['login_by_phone'], '1',
        reason: 'without this flag the site does not normalise the number at all');
    expect(sent.single['country_code'], '+20');
    expect(sent.single.containsKey('username_email'), isFalse);
    expect(sent.single['password'], 'secret');
    expect(sent.single['device_name'], 'test device');

    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a refused phone sign-in is not retried as a username', (t) async {
    final paths = <Map<String, dynamic>>[];
    signInRequest = (path, body) async {
      paths.add(body);
      return {
        'statusCode': 400,
        'body': {'status': 'error', 'message': wrongPassword, 'code': 'invalid_credentials'},
      };
    };
    await pumpForm(t);

    await t.tap(find.byKey(const Key('signin_mode_phone')));
    await settle(t);
    await t.enterText(find.byKey(const Key('signin_phone')), '01012345678');
    await t.enterText(find.byType(TextFormField).last, 'secret');
    await t.tap(find.byKey(const Key('signin_submit')));
    await settle(t);

    expect(paths, hasLength(1), reason: 'one attempt, one request');
    expect(paths.every((b) => !b.containsKey('username_email')), isTrue,
        reason: 'the number is never sent again as a username');
    expect(find.byKey(const Key('signin_phone')), findsOneWidget,
        reason: 'the form stays on the path he chose');

    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a number too short is stopped before any request', (t) async {
    var calls = 0;
    signInRequest = (path, body) async {
      calls++;
      return {
        'statusCode': 400,
        'body': {'status': 'error', 'message': wrongPassword, 'code': 'invalid_credentials'},
      };
    };
    await pumpForm(t);

    await t.tap(find.byKey(const Key('signin_mode_phone')));
    await settle(t);
    await t.enterText(find.byKey(const Key('signin_phone')), '12345');
    await t.enterText(find.byType(TextFormField).last, 'secret');
    await t.tap(find.byKey(const Key('signin_submit')));
    await settle(t);

    expect(calls, 0);
    expect(find.text('Enter a valid phone number'), findsOneWidget);

    await t.pumpWidget(const SizedBox());
  });

  testWidgets('switching back to the account path sends the username again', (t) async {
    final sent = <Map<String, dynamic>>[];
    signInRequest = (path, body) async {
      sent.add(body);
      return {
        'statusCode': 400,
        'body': {'status': 'error', 'message': wrongPassword, 'code': 'invalid_credentials'},
      };
    };
    await pumpForm(t);

    await t.tap(find.byKey(const Key('signin_mode_phone')));
    await settle(t);
    await t.tap(find.byKey(const Key('signin_mode_account')));
    await settle(t);

    await t.enterText(find.byType(TextFormField).at(0), 'mahmoud');
    await t.enterText(find.byType(TextFormField).at(1), 'secret');
    await t.tap(find.byKey(const Key('signin_submit')));
    await settle(t);

    expect(sent.single['username_email'], 'mahmoud');
    expect(sent.single.containsKey('login_by_phone'), isFalse);

    await t.pumpWidget(const SizedBox());
  });
}
