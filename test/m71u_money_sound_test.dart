import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/src/localization.dart' show Localization;
import 'package:easy_localization/src/translations.dart' show Translations;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/screens/feed/wallet_actions.dart';
import 'package:alsrori_app/utilities/money_sound.dart';

/// The money-sent chime belongs to a confirmed success only. The transfer call itself is
/// stubbed here: no real transfer is made and no PIN is ever checked by the server.
void _load() {
  final map = jsonDecode(File('assets/translations/en-US.json').readAsStringSync())
      as Map<String, dynamic>;
  Localization.load(const Locale('en', 'US'), translations: Translations(map));
}

const _to = {'user_id': '42', 'user_name': 'sara', 'user_fullname': 'Sara Ahmed'};

Future<void> pumpSend(WidgetTester t,
    {required Future<Map<String, dynamic>> Function(String, Map<String, dynamic>) post}) async {
  await t.pumpWidget(ProviderScope(
    child: MaterialApp(
      home: SendMoneyScreen(
        maxLabel: '100.00',
        max: 0,
        balance: 100,
        balanceLabel: '100.00',
        post: post,
        to: _to,
      ),
    ),
  ));
  await t.pump();
}

Future<void> drive(WidgetTester t) async {
  await t.enterText(find.byKey(const Key('send_amount')), '5');
  await t.enterText(find.byKey(const Key('send_pin')), '12345678');
  await t.tap(find.byKey(const Key('send_go')));
  for (var i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 30));
  }
  await t.tap(find.byKey(const Key('send_confirm')));
  for (var i = 0; i < 8; i++) {
    await t.pump(const Duration(milliseconds: 30));
  }
}

void main() {
  final calls = <bool>[];
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    calls.clear();
    playMoneySent = ({required bool enabled}) async => calls.add(enabled);
  });
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    _load();
  });

  test('the bundled sound is the file he picked, byte for byte', () {
    final bytes = moneySentSoundBytes;
    expect(bytes.length, 26541, reason: 'the original file length, not an approximation');
    expect(bytes.sublist(0, 4), [0x49, 0x44, 0x33, 0x04],
        reason: 'ID3v2.4 tag then a real MPEG frame, so this is a playable MP3');
    expect(bytes.sublist(bytes.length - 4), [0x55, 0x55, 0x55, 0x55],
        reason: 'the tail matches the original too, so the middle is not shifted');
  });

  test('the chime is written to a file the player can open', () async {
    final f = await moneySentSoundFile();
    expect(await f.length(), moneySentSoundBytes.length);
    final onDisk = await f.readAsBytes();
    expect(onDisk.sublist(0, 8), moneySentSoundBytes.sublist(0, 8));
  });

  test('a missing sound setting counts as on, an off setting does not', () {
    expect(soundsOn({}), isTrue);
    expect(soundsOn({'chat_sound': '1'}), isTrue);
    expect(soundsOn({'chat_sound': '0'}), isFalse);
    expect(soundsOn({'chat_sound': 0}), isFalse);
  });

  testWidgets('a confirmed transfer plays the chime once', (t) async {
    String? path;
    await pumpSend(t, post: (p, body) async {
      path = p;
      return {
        'statusCode': 200,
        'body': {'status': 'success'}
      };
    });
    await drive(t);
    expect(path, 'feed/wallet/transfer', reason: 'the existing transfer route, unchanged');
    expect(calls, [true], reason: 'one chime, and the sound setting was on');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a refused transfer stays silent', (t) async {
    await pumpSend(t, post: (p, body) async => {
          'statusCode': 400,
          'body': {'status': 'error', 'message': 'You must enter valid amount of money'}
        });
    await drive(t);
    expect(calls, isEmpty);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('an unknown outcome stays silent', (t) async {
    await pumpSend(t, post: (p, body) async => throw Exception('offline'));
    await drive(t);
    expect(calls, isEmpty);
    await t.pumpWidget(const SizedBox());
  });
}
