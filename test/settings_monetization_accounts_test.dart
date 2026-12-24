import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/screens/settings/accounts_settings_screen.dart';
import 'package:alsrori_app/screens/settings/monetization_settings_screen.dart';

/// The two settings the site added: monetisation (read, then save only what changed) and the
/// linked accounts list with Google's link and unlink. Neither decides anything locally: the
/// site's own flags turn the buttons on and its own words are shown when it refuses.
Future<void> _pump(WidgetTester t, Widget screen) async {
  await t.binding.setSurfaceSize(const Size(420, 1600));
  addTearDown(() => t.binding.setSurfaceSize(null));
  await t.pumpWidget(MaterialApp(home: screen));
  await t.pumpAndSettle();
}

Map<String, dynamic> _accounts({
  List<Map<String, dynamic>> providers = const [],
  bool hasPassword = true,
  String googleClientId = '814933263679-cgchm2kg3hjq0duqvn7admi8t71n3q8c.apps.googleusercontent.com',
}) =>
    {
      'statusCode': 200,
      'body': {
        'status': 'success',
        'data': {
          'has_password': hasPassword ? 1 : 0,
          'can_unlink': true,
          'google_client_id': googleClientId,
          'providers': providers,
        }
      }
    };

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AccountsSettingsScreen.googleTokenOverride = null;
  });
  tearDown(() => AccountsSettingsScreen.googleTokenOverride = null);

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

  testWidgets('linking Google posts the ID token to its own route', (t) async {
    accountsSettingsRequest = () async => _accounts(providers: [
          {'provider': 'google', 'label': 'Google', 'enabled': true, 'connected': false, 'can_link': true, 'can_unlink': false},
        ]);
    AccountsSettingsScreen.googleTokenOverride = () async => 'google-id-token';
    final paths = <String>[];
    final bodies = <Map<String, dynamic>>[];
    final client = MockClient((r) async {
      paths.add(r.url.path);
      bodies.add(Map<String, dynamic>.from(jsonDecode(r.body) as Map));
      return http.Response(jsonEncode({'status': 'success', 'data': {}}), 200);
    });
    await http.runWithClient(() async {
      await _pump(t, const AccountsSettingsScreen());
      final link = t.widget<TextButton>(find.byKey(const Key('account_link_google')));
      expect(link.onPressed, isNotNull, reason: 'the site said can_link');
      await t.tap(find.byKey(const Key('account_link_google')));
      await t.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate,
          const Duration(seconds: 5));
    }, () => client);

    expect(paths.single, endsWith('/apis/php/feed/settings/accounts/google'));
    expect(bodies.single['id_token'], 'google-id-token');
  });

  testWidgets('unlinking posts to the provider unlink route', (t) async {
    accountsSettingsRequest = () async => _accounts(providers: [
          {'provider': 'google', 'label': 'Google', 'enabled': true, 'connected': true, 'account_id': 'mahmoud@gmail.com', 'can_link': false, 'can_unlink': true},
        ]);
    final paths = <String>[];
    final client = MockClient((r) async {
      paths.add(r.url.path);
      return http.Response(jsonEncode({'status': 'success', 'data': {}}), 200);
    });
    await http.runWithClient(() async {
      await _pump(t, const AccountsSettingsScreen());
      expect(find.textContaining('mahmoud@gmail.com'), findsOneWidget);
      await t.tap(find.byKey(const Key('account_unlink_google')));
      await t.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate,
          const Duration(seconds: 5));
    }, () => client);

    expect(paths.single, endsWith('/apis/php/feed/settings/accounts/google/unlink'));
  });

  testWidgets('the site\'s refusal is shown word for word', (t) async {
    accountsSettingsRequest = () async => _accounts(providers: [
          {'provider': 'google', 'label': 'Google', 'enabled': true, 'connected': false, 'can_link': true},
        ]);
    AccountsSettingsScreen.googleTokenOverride = () async => 'bad-token';
    final client = MockClient((r) async => http.Response(
        jsonEncode({'status': 'error', 'message': 'This Google account belongs to another user'}), 401));
    await http.runWithClient(() async {
      await _pump(t, const AccountsSettingsScreen());
      await t.tap(find.byKey(const Key('account_link_google')));
      await t.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate,
          const Duration(seconds: 5));
    }, () => client);

    expect(find.text('This Google account belongs to another user'), findsOneWidget);
  });

  testWidgets('only Google can be linked from the app, and only when the site allows it', (t) async {
    accountsSettingsRequest = () async => _accounts(providers: [
          {'provider': 'facebook', 'label': 'Facebook', 'enabled': true, 'connected': false, 'can_link': true},
          {'provider': 'google', 'label': 'Google', 'enabled': true, 'connected': false, 'can_link': false},
          {'provider': 'apple', 'label': 'Apple', 'enabled': false, 'connected': false, 'can_link': true},
        ]);
    await _pump(t, const AccountsSettingsScreen());

    expect(t.widget<TextButton>(find.byKey(const Key('account_link_facebook'))).onPressed, isNull);
    expect(t.widget<TextButton>(find.byKey(const Key('account_link_google'))).onPressed, isNull,
        reason: 'the site said can_link is false');
    expect(find.byKey(const Key('account_provider_apple')), findsNothing, reason: 'not enabled');
    expect(find.textContaining('not available from the app'), findsOneWidget);
  });

  testWidgets('an account with no password is told before unlinking', (t) async {
    accountsSettingsRequest = () async => _accounts(hasPassword: false, providers: [
          {'provider': 'google', 'label': 'Google', 'enabled': true, 'connected': true, 'can_link': false, 'can_unlink': true},
        ]);
    await _pump(t, const AccountsSettingsScreen());
    expect(find.byKey(const Key('accounts_no_password')), findsOneWidget);
  });
}
