import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/providers/system_provider.dart';
import 'package:alsrori_app/screens/conversation/components/chat_composer.dart';
import 'package:alsrori_app/screens/feed/money_gifts.dart';
import 'package:alsrori_app/screens/feed/wallet_actions.dart';

const _strings = {
  'Send money': 'Send money',
  'Write a message': 'Write a message',
  'Search for a user': 'Search for a user',
  'Amount': 'Amount',
  'Review': 'Review',
  'Wallet balance': 'Wallet balance',
  'Maximum per transfer': 'Maximum per transfer',
  'Change': 'Change',
  'Confirm': 'Confirm',
  'Cancel': 'Cancel',
  'Send': 'Send',
  'Set your wallet PIN first': 'Set your wallet PIN first',
  'Set wallet PIN': 'Set wallet PIN',
  'You must enter valid amount of money': 'You must enter valid amount of money',
  'You must search for a user to send money to': 'You must search for a user to send money to',
  'Please enter your 8-digit PIN code to authorize this transaction':
      'Please enter your 8-digit PIN code to authorize this transaction',
};

const recipient = {'user_id': '42', 'user_name': 'sara', 'user_fullname': 'Sara Ahmed'};

class _DiskAssetLoader extends AssetLoader {
  const _DiskAssetLoader();

  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async {
    final code = (locale.countryCode == null || locale.countryCode!.isEmpty)
        ? locale.languageCode
        : '${locale.languageCode}-${locale.countryCode}';
    final raw = await File('$path/$code.json').readAsString();
    return Map<String, dynamic>.from(jsonDecode(raw) as Map);
  }
}

Future<void> pumpComposer(WidgetTester t, {Map<String, dynamic>? moneyRecipient = recipient}) async {
  await EasyLocalization.ensureInitialized();
  await t.pumpWidget(ProviderScope(
    overrides: [systemProvider.overrideWithValue(<String, dynamic>{})],
    child: EasyLocalization(
      supportedLocales: const [Locale('en', 'US')],
      path: 'assets/translations',
      assetLoader: const _DiskAssetLoader(),
      fallbackLocale: const Locale('en', 'US'),
      startLocale: const Locale('en', 'US'),
      child: Builder(
        builder: (context) => MaterialApp(
          locale: context.locale,
          supportedLocales: context.supportedLocales,
          localizationsDelegates: context.localizationDelegates,
          home: Scaffold(
            body: Column(children: [
              Expanded(child: SizedBox()),
              ChatComposer(
                conversationId: 'c1',
                conversation: const {'conversation_id': 'c1', 'multiple_recipients': 0},
                moneyRecipient: moneyRecipient,
              ),
            ]),
          ),
        ),
      ),
    ),
  ));
  for (var i = 0; i < 20; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await t.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  var walletReads = <String>[];
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    walletReads = <String>[];
    moneyStatusFetcher = (path) async => {
          'statusCode': 200,
          'body': {'data': {'transfers_app_enabled': 1}},
        };
    walletGet = (path) async {
      walletReads.add(path);
      return {
        'statusCode': 200,
        'body': {
          'data': {
            'pin_set': 1,
            'balance': 100.0,
            'balance_formatted': '100.00',
            'transfer': {'enabled': true, 'max': 0, 'max_formatted': ''},
          }
        }
      };
    };
  });

  testWidgets('a one-to-one conversation offers the money control', (t) async {
    await pumpComposer(t);
    expect(find.byKey(const Key('chat_money')), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('no control when the conversation names no single recipient', (t) async {
    await pumpComposer(t, moneyRecipient: null);
    expect(find.byKey(const Key('chat_money')), findsNothing,
        reason: 'a group or an unnamed recipient is never guessed at');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('no control when the site says app transfers are off', (t) async {
    moneyStatusFetcher = (path) async => {
          'statusCode': 200,
          'body': {'data': {'transfers_app_enabled': 0}},
        };
    await pumpComposer(t);
    expect(find.byKey(const Key('chat_money')), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('an unreadable switch keeps the control hidden', (t) async {
    moneyStatusFetcher = (path) async => throw Exception('offline');
    await pumpComposer(t);
    expect(find.byKey(const Key('chat_money')), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('it opens the app transfer flow with the recipient already chosen', (t) async {
    await pumpComposer(t);
    await t.tap(find.byKey(const Key('chat_money')));
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 40));
    }

    expect(find.byKey(const Key('send_amount')), findsOneWidget,
        reason: 'the existing transfer screen, not a new one');
    expect(find.text('Sara Ahmed'), findsOneWidget,
        reason: 'the recipient is filled in');
    expect(walletReads, ['feed/wallet']);
    expect(find.byKey(const Key('send_confirm')), findsNothing,
        reason: 'nothing is sent by opening the flow');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('the flow keeps its own checks: no amount, no confirm step', (t) async {
    await pumpComposer(t);
    await t.tap(find.byKey(const Key('chat_money')));
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 40));
    }
    await t.tap(find.byKey(const Key('send_go')));
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 30));
    }
    expect(find.text('You must enter valid amount of money'), findsOneWidget);
    expect(find.byKey(const Key('send_confirm')), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a wallet without a PIN asks for the PIN first, not for money', (t) async {
    walletGet = (path) async {
      walletReads.add(path);
      return {
        'statusCode': 200,
        'body': {
          'data': {'pin_set': 0, 'balance': 100.0, 'balance_formatted': '100.00'}
        }
      };
    };
    await pumpComposer(t);
    await t.tap(find.byKey(const Key('chat_money')));
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 40));
    }
    expect(find.text('Set your wallet PIN first'), findsOneWidget);
    expect(find.byKey(const Key('send_amount')), findsNothing);
    await t.pumpWidget(const SizedBox());
  });
}
