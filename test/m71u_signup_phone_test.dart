import 'package:easy_localization/src/localization.dart';
import 'package:easy_localization/src/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/providers/system_provider.dart';
import 'package:alsrori_app/screens/sign_up/components/sign_up_form.dart';

const _strings = {
  'Username': 'Username',
  'Enter valid username': 'Enter valid username',
  'Email': 'Email',
  'Enter valid email': 'Enter valid email',
  'Phone Number (e.g +1234567890)': 'Phone Number (e.g +1234567890)',
  'Enter valid phone': 'Enter valid phone',
  'Password': 'Password',
  'Enter valid password': 'Enter valid password',
  'Sign Up': 'Sign Up',
};

/* the site's own signup now requires the phone, so the app asks for it and refuses
   to send a signup without it, whether or not SMS activation is switched on */
Future<void> pumpSignUp(WidgetTester t, {Map<String, dynamic> system = const {}}) async {
  t.view.physicalSize = const Size(420, 2400);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
  await Localization.load(
    const Locale('en', 'US'),
    translations: Translations({'en_US': _strings}),
  );
  await t.pumpWidget(ProviderScope(
    overrides: [systemProvider.overrideWithValue(system)],
    child: const MaterialApp(home: Scaffold(body: SingleChildScrollView(child: SignUpForm()))),
  ));
  for (var i = 0; i < 20; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await t.pump(const Duration(milliseconds: 50));
  }
}

Future<void> submit(WidgetTester t) async {
  await t.ensureVisible(find.text('Sign Up'));
  await t.tap(find.text('Sign Up'));
  for (var i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 30));
  }
}

void main() {
  var calls = 0;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    calls = 0;
    signUpRequest = (path, body) async {
      calls++;
      return {'statusCode': 400, 'body': {'status': 'error', 'message': 'no'}};
    };
  });

  testWidgets('the phone is asked for even with SMS activation off', (t) async {
    await pumpSignUp(t);
    expect(find.byKey(const Key('signup_phone')), findsOneWidget,
        reason: 'the field used to appear only when activation was by SMS');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a signup without a phone never leaves the app', (t) async {
    await pumpSignUp(t);
    await submit(t);
    expect(calls, 0);
    expect(find.text('Enter valid phone'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a phone too short is refused before any request', (t) async {
    await pumpSignUp(t);
    await t.enterText(find.byKey(const Key('signup_phone')), '12345');
    await submit(t);
    expect(calls, 0);
    expect(find.text('Enter valid phone'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a phone the site can take clears that error', (t) async {
    await pumpSignUp(t);
    await t.enterText(find.byKey(const Key('signup_phone')), '+201012345678');
    await submit(t);
    expect(find.text('Enter valid phone'), findsNothing,
        reason: 'the phone is no longer what stops the signup');
    await t.pumpWidget(const SizedBox());
  });
}
