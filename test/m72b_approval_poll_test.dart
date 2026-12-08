import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/src/localization.dart' show Localization;
import 'package:easy_localization/src/translations.dart' show Translations;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/providers/user_provider.dart';
import 'package:alsrori_app/screens/approval/approval_screen.dart';

/* The waiting page used to sit still until the app was reopened. It now asks GET app/settings on
   its own: 10s, then 1.5x up to a 60s ceiling, no request while the screen is not visible. These
   tests stub the site's answer, so nothing reaches the host, and prove the timing, the backoff, the
   quiet-when-hidden rule and that a rejection shows the admin's reason. */

void _load() {
  final map = jsonDecode(File('assets/translations/en-US.json').readAsStringSync())
      as Map<String, dynamic>;
  Localization.load(const Locale('en', 'US'), translations: Translations(map));
}

class _U extends UserNotifier {
  @override
  Map<String, dynamic> build() => {'user_approved': '0', 'user_group': '3'};
}

Map<String, dynamic> _answer(String approved, {String? reason}) => {
      'statusCode': 200,
      'body': {
        'status': 'success',
        'data': {
          'user': {
            'user_approved': approved,
            'user_group': '3',
            'user_rejection_reason': reason,
          },
          'system': {'users_approval_enabled': '1'},
        },
      },
    };

Future<void> _pump(WidgetTester t, Widget child) async {
  await t.pumpWidget(ProviderScope(
    overrides: [userProvider.overrideWith(_U.new)],
    child: MaterialApp(home: child),
  ));
  await t.pump();
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized();
    _load();
  });

  final original = approvalStateApi;
  tearDown(() => approvalStateApi = original);

  testWidgets('a rejection arrives on its own and shows the reason', (t) async {
    var calls = 0;
    approvalStateApi = () async {
      calls++;
      return _answer('2', reason: 'Photos were unreadable');
    };
    await _pump(t, const ApprovalScreen());
    expect(calls, 0, reason: 'nothing before the first interval');
    await t.pump(const Duration(seconds: 10));
    await t.pump();
    expect(calls, 1, reason: 'first check at 10s');
    expect(find.text('Your account was not approved'), findsOneWidget);
    expect(find.text('Photos were unreadable'), findsOneWidget);
  });

  testWidgets('quiet rounds back off 1.5x from 10s', (t) async {
    var calls = 0;
    approvalStateApi = () async {
      calls++;
      return _answer('0');
    };
    await _pump(t, const ApprovalScreen());
    await t.pump(const Duration(seconds: 10));
    await t.pump();
    expect(calls, 1);
    await t.pump(const Duration(seconds: 15));
    await t.pump();
    expect(calls, 2, reason: 'second check 15s later');
    await t.pump(const Duration(seconds: 15));
    await t.pump();
    expect(calls, 2, reason: 'third check waits 22.5s, not 15');
    await t.pump(const Duration(seconds: 8));
    await t.pump();
    expect(calls, 3, reason: 'third check lands at 22.5s');
  });

  testWidgets('no request is made while the screen is not visible', (t) async {
    var calls = 0;
    approvalStateApi = () async {
      calls++;
      return _answer('0');
    };
    await _pump(t, const TickerMode(enabled: false, child: ApprovalScreen()));
    await t.pump(const Duration(seconds: 10));
    await t.pump();
    await t.pump(const Duration(seconds: 30));
    await t.pump();
    expect(calls, 0, reason: 'hidden screen asks nothing');
  });
}
