import 'package:easy_localization/src/localization.dart';
import 'package:easy_localization/src/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/screens/sign_in/components/sign_in_form.dart';

const _strings = {
  'Email or Username': 'Email or Username',
  'Enter valid email or username': 'Enter valid email or username',
  'Password': 'Password',
  'Enter valid password': 'Enter valid password',
  'Forgotten password?': 'Forgotten password?',
  'Sign In': 'Sign In',
  'Try again in': 'Try again in',
  'Wrong password. Tries left before a 10 minute lockout':
      'Wrong password. Tries left before a 10 minute lockout',
};

const wrongPassword = 'Please re-enter your password, The password you entered is incorrect';
const lockedOut = 'Your account is currently locked out. Please try again later!';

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

Future<void> submit(WidgetTester t) async {
  await t.enterText(find.byType(TextFormField).at(0), 'mahmoud');
  await t.enterText(find.byType(TextFormField).at(1), 'secret');
  await t.tap(find.byKey(const Key('signin_submit')));
  for (var i = 0; i < 4; i++) {
    await t.pump(const Duration(milliseconds: 30));
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    signInDeviceInfo = () async => {'name': 'test device', 'systemVersion': '1.0'};
  });

  testWidgets('a locked-out answer shows the countdown and disables the button', (t) async {
    signInRequest = (path, body) async => {
          'statusCode': 400,
          'body': {'status': 'error', 'message': lockedOut, 'code': 'locked_out', 'retry_after': 300},
        };
    await pumpForm(t);
    await submit(t);

    expect(find.byKey(const Key('lockout_notice')), findsOneWidget);
    expect(find.text('Try again in 5:00'), findsOneWidget);
    expect(find.text(lockedOut), findsOneWidget, reason: "the site's own words are kept");
    final button = t.widget<ElevatedButton>(find.byKey(const Key('signin_submit')));
    expect(button.onPressed, isNull, reason: 'the button waits the lockout out');

    await t.pumpWidget(const SizedBox());
  });

  testWidgets('two wrong passwords show the tries left, and none are shown before that', (t) async {
    signInRequest = (path, body) async => {
          'statusCode': 400,
          'body': {'status': 'error', 'message': wrongPassword, 'code': 'invalid_credentials'},
        };
    await pumpForm(t);
    await submit(t);
    expect(find.byKey(const Key('signin_attempts_hint')), findsNothing, reason: 'one failure is not worth a warning');

    await submit(t);
    expect(find.text('Wrong password. Tries left before a 10 minute lockout: 3'), findsOneWidget);

    await submit(t);
    expect(find.text('Wrong password. Tries left before a 10 minute lockout: 2'), findsOneWidget);

    final button = t.widget<ElevatedButton>(find.byKey(const Key('signin_submit')));
    expect(button.onPressed, isNotNull, reason: 'a wrong password never disables the form');

    await t.pumpWidget(const SizedBox());
  });

  testWidgets('an unreadable answer shows its message and raises no warning', (t) async {
    signInRequest = (path, body) async => {
          'statusCode': 500,
          'body': {'status': 'error', 'message': 'Server error'},
        };
    await pumpForm(t);
    await submit(t);
    await submit(t);

    expect(find.byKey(const Key('signin_attempts_hint')), findsNothing);
    expect(find.byKey(const Key('lockout_notice')), findsNothing);
    expect(find.text('Server error'), findsOneWidget);

    await t.pumpWidget(const SizedBox());
  });

  testWidgets('the sign-in call is sent with the fields and the device details', (t) async {
    Map<String, dynamic>? sent;
    signInRequest = (path, body) async {
      sent = body;
      return {
        'statusCode': 400,
        'body': {'status': 'error', 'message': wrongPassword, 'code': 'invalid_credentials'},
      };
    };
    await pumpForm(t);
    await submit(t);

    expect(sent?['username_email'], 'mahmoud');
    expect(sent?['password'], 'secret');
    expect(sent?['device_name'], 'test device');
    expect(sent?['device_os_version'], '1.0');
    expect(sent?['device_type'], anyOf('A', 'I'));

    await t.pumpWidget(const SizedBox());
  });
}
