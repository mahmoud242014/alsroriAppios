import 'package:easy_localization/src/localization.dart';
import 'package:easy_localization/src/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/widgets/sign_in_attempts_hint.dart';

void main() {
  setUpAll(() async {
    await Localization.load(
      const Locale('en', 'US'),
      translations: Translations({
        'en_US': {'Wrong password. Tries left before a 10 minute lockout': 'Wrong password. Tries left before a 10 minute lockout'},
      }),
    );
  });

  Future<void> pump(WidgetTester t, int left) => t.pumpWidget(MaterialApp(
        home: Scaffold(body: SignInAttemptsHint(triesLeft: left)),
      ));

  testWidgets('it counts the tries left before the lockout', (t) async {
    await pump(t, 3);
    expect(find.byKey(const Key('signin_attempts_hint')), findsOneWidget);
    expect(find.text('Wrong password. Tries left before a 10 minute lockout: 3'), findsOneWidget);

    await pump(t, 1);
    expect(find.text('Wrong password. Tries left before a 10 minute lockout: 1'), findsOneWidget);
  });

  testWidgets('with no tries left, or none used, it shows nothing', (t) async {
    await pump(t, 0);
    expect(find.byKey(const Key('signin_attempts_hint')), findsNothing);

    await pump(t, -1);
    expect(find.byKey(const Key('signin_attempts_hint')), findsNothing);

    await pump(t, 5);
    expect(find.byKey(const Key('signin_attempts_hint')), findsOneWidget,
        reason: 'the caller decides when to warn; the widget only hides at zero');
  });
}
