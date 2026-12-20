import 'dart:convert';
import 'dart:io';

import 'package:alsrori_app/screens/feed/live_gift_sheet.dart';
import 'package:alsrori_app/utilities/gift_attempt_store.dart';
import 'package:alsrori_app/utilities/gift_pin.dart';
import 'package:alsrori_app/utilities/live_api.dart';
import 'package:alsrori_app/utilities/live_gift_send.dart';
import 'package:easy_localization/src/localization.dart' show Localization;
import 'package:easy_localization/src/translations.dart' show Translations;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_fonts.dart';

const _gift = LiveGift(
    id: '2', name: 'Crown', image: '', price: 12, priceFormatted: '12 ج.م');
const _acct = 'acct-fingerprint';

void _loadArabic() => Localization.load(
      const Locale('ar', 'SA'),
      translations: Translations(
          jsonDecode(File('assets/translations/ar-SA.json').readAsStringSync())
              as Map<String, dynamic>),
    );

Widget _sheet({
  required GiftAttemptStore store,
  required List<String> keys,
  required Future<Map<String, dynamic>> Function(String, Map<String, dynamic>)
      transport,
  String postId = '42',
  String marker = _acct,
}) =>
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(),
      builder: (_, child) =>
          Directionality(textDirection: TextDirection.rtl, child: child!),
      home: Scaffold(
        body: LiveGiftSheet(
          postId: postId,
          gifts: const [_gift],
          balanceText: '70.00',
          balanceRaw: 70,
          attemptStore: store,
          accountMarker: () async => marker,
          senderFor: (gift, eventId, pin) {
            keys.add(eventId);
            return LiveGiftSender(
              postId: postId,
              giftId: gift.id,
              eventId: eventId,
              walletPin: pin,
              transport: transport,
              wallet: () async => (raw: 70.0, text: '70.00'),
            );
          },
        ),
      ),
    );

Future<void> _tapGift(WidgetTester t) async {
  await t.pump();
  for (var i = 0;
      i < 20 && find.byKey(const ValueKey('live_gift_2')).evaluate().isEmpty;
      i++) {
    await t.pump(const Duration(milliseconds: 50));
  }
  await t.tap(find.byKey(const ValueKey('live_gift_2')));
  await t.pump();
  await t.tap(find.byKey(const ValueKey('live_gift_send')));
  for (var i = 0; i < 12; i++) {
    await t.pump(const Duration(milliseconds: 60));
  }
}

void main() {
  setUpAll(loadAppFonts);

  group('the recovery store', () {
    test('a slot is the account, the scope and the gift, and nothing else', () {
      final slot =
          giftAttemptSlot(account: 'fp1', scope: 'live:42', giftId: '2');
      expect(slot, 'fp1|live:42|2');
      expect(giftAttemptSlot(account: 'fp1', scope: 'call:42', giftId: '2'),
          isNot(slot),
          reason: 'a room and a call with the same id are different scopes');
    });

    test(
        'the account marker survives a new login and is invisible to another account',
        () {
      expect(accountFingerprint('7'), accountFingerprint('7'),
          reason:
              'the same account finds its own attempt after signing in again');
      expect(accountFingerprint('7'), isNot(accountFingerprint('8')),
          reason: 'another account cannot see this one\'s attempt');
      expect(accountFingerprint('7').length, 32,
          reason: 'the marker is a fixed-width fingerprint, not the id itself');
    });

    test('an unresolved attempt is never silently replaced by another key',
        () async {
      final store = MemoryGiftAttemptStore();
      expect(await store.remember('slot', 'k-1'), isTrue);
      expect(await store.remember('slot', 'k-2'), isFalse);
      expect((await store.unresolved('', 'slot')).length, 0);
      await store.forget('slot');
      expect(await store.remember('slot', 'k-2'), isTrue);
    });
  });

  group('what counts as settled', () {
    Map<String, dynamic> coded(String code) => {
          'statusCode': 400,
          'body': {'status': 'error', 'code': code, 'message': 'x||$code'},
        };
    test('a typed denial spends the key, and nothing else does', () {
      expect(isDefinitiveGiftDenial(coded('INSUFFICIENT_BALANCE')), isTrue);
      expect(isDefinitiveGiftDenial(coded('GIFT_NOT_RECORDED')), isTrue);
      expect(isDefinitiveGiftDenial(coded('GIFT_IN_FLIGHT')), isFalse);
      expect(isDefinitiveGiftDenial(coded('SOMETHING_NEW')), isFalse);
      expect(
          isDefinitiveGiftDenial({
            'statusCode': 400,
            'body': {'status': 'error', 'message': 'رصيدك مش كافي'}
          }),
          isFalse,
          reason: 'an uncoded refusal leaves the key where it is');
    });
  });

  testWidgets(
      'in flight: the site sentence is shown, the key stays, nothing is resent on its own',
      (t) async {
    _loadArabic();
    t.view.physicalSize = const Size(360, 780);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final store = MemoryGiftAttemptStore();
    final keys = <String>[];
    var calls = 0;
    await t.pumpWidget(_sheet(
      store: store,
      keys: keys,
      transport: (p, b) async {
        calls++;
        return {
          'statusCode': 409,
          'body': {
            'status': 'error',
            'code': 'GIFT_IN_FLIGHT',
            'message': 'الهدية قيد التنفيذ||GIFT_IN_FLIGHT'
          },
        };
      },
    ));
    await _tapGift(t);
    expect(calls, 1, reason: 'an in-flight gift is never resent on its own');
    expect(find.text('الهدية قيد التنفيذ'), findsOneWidget);
    expect(find.textContaining('||'), findsNothing);
    expect((await store.unresolved(_acct, 'live:42'))['2'], keys.first);

    await _tapGift(t);
    expect(keys.length, 2);
    expect(keys.last, keys.first, reason: 'the retry is the same attempt');
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump();
  });

  testWidgets(
      'an unanswered attempt survives the sheet being closed and reopened',
      (t) async {
    _loadArabic();
    t.view.physicalSize = const Size(360, 780);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final store = MemoryGiftAttemptStore();
    final keys = <String>[];
    Future<Map<String, dynamic>> offline(
            String p, Map<String, dynamic> b) async =>
        throw Exception('offline');

    await t.pumpWidget(_sheet(store: store, keys: keys, transport: offline));
    await _tapGift(t);
    expect(keys.length, 1);
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump();
    await t.pumpWidget(_sheet(store: store, keys: keys, transport: offline));
    await _tapGift(t);
    expect(keys.length, 2);
    expect(keys.last, keys.first,
        reason: 'a new key here would be a second charge for the same tap');
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump();
  });

  testWidgets('a typed denial settles the attempt and releases the slot',
      (t) async {
    _loadArabic();
    t.view.physicalSize = const Size(360, 780);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final store = MemoryGiftAttemptStore();
    final keys = <String>[];
    await t.pumpWidget(_sheet(
      store: store,
      keys: keys,
      transport: (p, b) async => {
        'statusCode': 400,
        'body': {
          'status': 'error',
          'code': 'INSUFFICIENT_BALANCE',
          'message': 'الرصيد لا يكفي||INSUFFICIENT_BALANCE'
        },
      },
    ));
    await _tapGift(t);
    expect(keys.length, 1);
    expect(await store.unresolved(_acct, 'live:42'), isEmpty,
        reason:
            'a pre-debit denial means nothing was charged and the key is spent');
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump();
  });

  testWidgets(
      'storage that cannot be read blocks the send, with no charge and a clear reason',
      (t) async {
    _loadArabic();
    t.view.physicalSize = const Size(360, 780);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final store = MemoryGiftAttemptStore()..broken = true;
    final keys = <String>[];
    await t.pumpWidget(_sheet(
      store: store,
      keys: keys,
      transport: (p, b) async => {
        'statusCode': 200,
        'body': {'status': 'success', 'data': {}}
      },
    ));
    await _tapGift(t);
    expect(keys, isEmpty,
        reason: 'a paid send never goes out without a recovery slot');
    expect(find.byKey(const ValueKey('live_gift_notice')), findsOneWidget,
        reason: 'a blocked send says why, and says nothing was charged');
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump();
  });

  testWidgets('no account marker blocks the send rather than sending unkeyed',
      (t) async {
    _loadArabic();
    t.view.physicalSize = const Size(360, 780);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final store = MemoryGiftAttemptStore();
    final keys = <String>[];
    await t.pumpWidget(_sheet(
      store: store,
      keys: keys,
      marker: '',
      transport: (p, b) async => {
        'statusCode': 200,
        'body': {'status': 'success', 'data': {}}
      },
    ));
    await _tapGift(t);
    expect(keys, isEmpty);
    expect(find.byKey(const ValueKey('live_gift_notice')), findsOneWidget,
        reason: 'a blocked send says why, in the app language');
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump();
  });

  testWidgets(
      'an unsettled attempt on another gift blocks this one instead of replacing it',
      (t) async {
    _loadArabic();
    t.view.physicalSize = const Size(360, 780);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final store = MemoryGiftAttemptStore();
    await store.remember(
        giftAttemptSlot(account: _acct, scope: 'live:42', giftId: '1'),
        'k-other');
    final keys = <String>[];
    var calls = 0;
    await t.pumpWidget(_sheet(
      store: store,
      keys: keys,
      transport: (p, b) async {
        calls++;
        return {
          'statusCode': 200,
          'body': {'status': 'success', 'data': {}}
        };
      },
    ));
    await _tapGift(t);
    expect(calls, 0,
        reason: 'the other attempt is not overridden by a new charge');
    expect(find.byKey(const ValueKey('live_gift_notice')), findsOneWidget,
        reason: 'the sheet says another gift here is still unconfirmed');
    expect(
        await store.unresolved(_acct, 'live:42'), containsPair('1', 'k-other'));
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump();
  });
}
