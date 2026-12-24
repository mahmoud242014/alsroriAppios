import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/settings/accounts_settings_screen.dart';
import 'package:alsrori_app/screens/settings/monetization_settings_screen.dart';

/// The two settings the site added: monetisation (read, then save only what changed) and the
/// linked accounts list. Neither route decides anything locally: the site's own flags are shown.
Future<void> _pump(WidgetTester t, Widget screen) async {
  await t.binding.setSurfaceSize(const Size(420, 1600));
  addTearDown(() => t.binding.setSurfaceSize(null));
  await t.pumpWidget(MaterialApp(home: screen));
  await t.pumpAndSettle();
}

void main() {
  Map<String, dynamic> monetization({bool verified = true, bool required = false}) => {
        'statusCode': 200,
        'body': {
          'status': 'success',
          'data': {
            'can_monetize_content': true,
            'monetization_enabled': false,
            'wallet_payment_enabled': true,
            'withdraw_enabled': true,
            'min_withdrawal': '100',
            'verification_required': required,
            'user_verified': verified,
            'enabled': false,
            'discount_enabled': false,
            'discount_percent': '10',
            'chat_price': '5',
            'call_price': '15',
            'balance': '75.00',
            'plans': [
              {'title': 'برونز', 'price': '50.00'}
            ],
          }
        }
      };

  testWidgets('monetization saves only what the viewer changed', (t) async {
    final bodies = <Map<String, dynamic>>[];
    monetizationRequest = () async => monetization();
    monetizationSaveRequest = (body) async {
      bodies.add(body);
      return {
        'statusCode': 200,
        'body': {'status': 'success', 'data': {}}
      };
    };
    await _pump(t, const MonetizationSettingsScreen());

    expect(find.byKey(const Key('monetization_enabled')), findsOneWidget);
    expect(find.textContaining('75.00'), findsOneWidget);

    await t.tap(find.byKey(const Key('monetization_enabled')));
    await t.pumpAndSettle();
    await t.ensureVisible(find.byKey(const Key('monetization_save')));
    await t.tap(find.byKey(const Key('monetization_save')));
    await t.pumpAndSettle();

    expect(bodies.length, 1);
    expect(bodies.single.containsKey('enabled'), isTrue);
    expect(bodies.single.containsKey('discount_percent'), isFalse, reason: 'never touched');
    expect(bodies.single.containsKey('chat_price'), isFalse);
    expect(bodies.single.containsKey('call_price'), isFalse);
  });

  testWidgets('an out of range discount never reaches the site', (t) async {
    var calls = 0;
    monetizationRequest = () async => monetization();
    monetizationSaveRequest = (body) async {
      calls++;
      return {
        'statusCode': 200,
        'body': {'status': 'success', 'data': {}}
      };
    };
    await _pump(t, const MonetizationSettingsScreen());
    await t.enterText(find.byKey(const Key('monetization_percent')), '150');
    await t.ensureVisible(find.byKey(const Key('monetization_save')));
    await t.tap(find.byKey(const Key('monetization_save')));
    await t.pumpAndSettle();

    expect(calls, 0);
    expect(find.byKey(const Key('monetization_save_error')), findsOneWidget);
  });

  testWidgets('a verified account is required before the switches work', (t) async {
    monetizationRequest = () async => monetization(verified: false, required: true);
    await _pump(t, const MonetizationSettingsScreen());

    expect(find.byKey(const Key('monetization_needs_verification')), findsOneWidget);
    final save = t.widget<FilledButton>(find.byKey(const Key('monetization_save')));
    expect(save.onPressed, isNull);
  });

  testWidgets('accounts: google is listed, its link is disabled, a linked one says so', (t) async {
    accountsSettingsRequest = () async => {
          'statusCode': 200,
          'body': {
            'status': 'success',
            'data': {
              'switch_accounts_enabled': true,
              'social_login_enabled': true,
              'providers': {'facebook': false, 'google': true},
              'accounts': [
                {'provider': 'google', 'name': 'mahmoud@gmail.com', 'is_current': true}
              ],
            }
          }
        };
    await _pump(t, const AccountsSettingsScreen());

    expect(find.byKey(const Key('account_provider_google')), findsOneWidget);
    expect(find.byKey(const Key('account_provider_facebook')), findsNothing, reason: 'the site closed it');
    expect(find.textContaining('mahmoud@gmail.com'), findsWidgets);
    expect(find.byKey(const Key('account_link_google')), findsNothing, reason: 'already linked');
  });

  testWidgets('accounts: an unlinked provider shows a disabled link button', (t) async {
    accountsSettingsRequest = () async => {
          'statusCode': 200,
          'body': {
            'status': 'success',
            'data': {
              'switch_accounts_enabled': false,
              'social_login_enabled': true,
              'providers': {'google': true},
              'accounts': [],
            }
          }
        };
    await _pump(t, const AccountsSettingsScreen());

    final link = t.widget<TextButton>(find.byKey(const Key('account_link_google')));
    expect(link.onPressed, isNull, reason: 'no route yet');
    expect(find.textContaining('Not linked'), findsOneWidget);
  });
}
