import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/screens/approval/approval_screen.dart';
import 'package:alsrori_app/utilities/accounts.dart';

/// A pending account must never be a trap: the approval screen has to be able to end the session
/// and drop the account, even when the site itself refuses the sign-out.
void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('leaving a pending approval ends the session and drops the account', () async {
    await addAccount(user: {'user_id': 7, 'user_name': 'pending'}, token: 't');
    var calls = 0;
    approvalSignOutApi = () async {
      calls++;
      return {
        'statusCode': 200,
        'body': {'status': 'success'}
      };
    };

    final gone = await leavePendingApproval();

    expect(calls, 1, reason: 'the site is asked to end the session');
    expect(await readAccounts(), isEmpty, reason: 'the account is off this phone');
    expect(await activeAccount(), isNull);
    expect(gone, isTrue);
  });

  test('a refused sign-out still frees the phone', () async {
    await addAccount(user: {'user_id': 7, 'user_name': 'pending'}, token: 't');
    approvalSignOutApi = () async => {
          'statusCode': 403,
          'body': <String, dynamic>{}
        };

    expect(await leavePendingApproval(), isTrue);
    expect(await readAccounts(), isEmpty,
        reason: 'a pending account cannot be held hostage by the server answer');
  });

  test('a sign-out that throws still frees the phone', () async {
    await addAccount(user: {'user_id': 7, 'user_name': 'pending'}, token: 't');
    approvalSignOutApi = () async => throw Exception('offline');

    expect(await leavePendingApproval(), isTrue);
    expect(await readAccounts(), isEmpty);
  });

  testWidgets('the pending approval screen carries the way out in two places', (t) async {
    await addAccount(user: {'user_id': 7, 'user_name': 'pending'}, token: 't');
    await t.pumpWidget(const ProviderScope(
      child: MaterialApp(home: ApprovalScreen()),
    ));
    await t.pump();
    expect(find.byKey(const Key('approval_sign_out')), findsOneWidget);
    expect(find.byKey(const Key('approval_sign_out_button')), findsOneWidget);
  });
}
