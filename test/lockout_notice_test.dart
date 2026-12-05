import 'package:easy_localization/src/localization.dart';
import 'package:easy_localization/src/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/widgets/lockout_notice.dart';

void main() {
  setUpAll(() async {
    await Localization.load(
      const Locale('en', 'US'),
      translations: Translations({
        'en_US': {'Try again in': 'Try again in'},
      }),
    );
  });

  testWidgets('it counts down one second at a time and reports when it is over', (t) async {
    var finished = 0;
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: LockoutNotice(remaining: const Duration(seconds: 3), onFinished: () => finished++),
      ),
    ));
    expect(find.text('Try again in 0:03'), findsOneWidget);

    await t.pump(const Duration(seconds: 1));
    expect(find.text('Try again in 0:02'), findsOneWidget);

    await t.pump(const Duration(seconds: 1));
    expect(find.text('Try again in 0:01'), findsOneWidget);
    expect(finished, 0, reason: 'still waiting');

    await t.pump(const Duration(seconds: 1));
    expect(finished, 1, reason: 'the button may come back now');

    await t.pump(const Duration(seconds: 2));
    expect(finished, 1, reason: 'it must not fire again after it finished');
  });

  testWidgets('minutes are formatted with two-digit seconds', (t) async {
    await t.pumpWidget(const MaterialApp(
      home: Scaffold(body: LockoutNotice(remaining: Duration(seconds: 125))),
    ));
    expect(find.text('Try again in 2:05'), findsOneWidget);
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets("the site's own message is shown under the clock", (t) async {
    await t.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: LockoutNotice(
          remaining: Duration(seconds: 30),
          message: 'Your account is currently locked out. Please try again later!',
        ),
      ),
    ));
    expect(find.byKey(const Key('lockout_message')), findsOneWidget);
    expect(find.text('Your account is currently locked out. Please try again later!'), findsOneWidget);
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('with no message from the site only the clock shows', (t) async {
    await t.pumpWidget(const MaterialApp(
      home: Scaffold(body: LockoutNotice(remaining: Duration(seconds: 30))),
    ));
    expect(find.byKey(const Key('lockout_message')), findsNothing);
    expect(find.byKey(const Key('lockout_countdown')), findsOneWidget);
    await t.pump(const Duration(seconds: 1));
  });

  test('a zero or negative wait never shows a negative clock', () {
    expect(formatLockout(Duration.zero), '0:00');
    expect(formatLockout(const Duration(seconds: -5)), '0:00');
    expect(formatLockout(const Duration(seconds: 9)), '0:09');
    expect(formatLockout(const Duration(seconds: 600)), '10:00');
  });
}
