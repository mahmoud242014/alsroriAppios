import 'dart:convert';
import 'dart:io';

import 'package:alsrori_app/screens/feed/live_gift_sheet.dart';
import 'package:alsrori_app/utilities/gift_attempt_store.dart';
import 'package:alsrori_app/utilities/live_api.dart';
import 'package:alsrori_app/utilities/live_gift_send.dart';
import 'package:easy_localization/src/localization.dart' show Localization;
import 'package:easy_localization/src/translations.dart' show Translations;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_fonts.dart';

const _gift = LiveGift(
    id: '2', name: 'Crown', image: '', price: 12, priceFormatted: '12 ج.م');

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
          accountMarker: () async => 'acct-fingerprint',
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
  for (var i = 0; i < 10; i++) {
    await t.pump(const Duration(milliseconds: 60));
  }
}

void main() {
  setUpAll(loadAppFonts);

  group('the recovery store', () {
    test(
        'a slot is the account marker, the scope and the gift, and nothing else',
        () {
      final slot =
          giftAttemptSlot(account: 'fp1', scope: 'live:42', giftId: '2');
      expect(slot, 'fp1|live:42|2');
      expect(giftAttemptSlot(account: 'fp1', scope: 'call:42', giftId: '2'),
          isNot(slot),
          reason: 'a room and a call with the same id are different scopes');
    });

    test('the account marker is a fingerprint, so no credential is ever stored',
        () {
      final marker = accountMarker('7', 'token-abc');
      expect(marker.contains('token-abc'), isFalse);
      expect(marker, accountMarker('7', 'token-abc'));
      expect(marker, isNot(accountMarker('7', 'token-xyz')),
          reason:
              'a new login is a new marker, so an old attempt cannot be reused');
    });

    test('an unresolved attempt is never silently replaced by another key',
        () async {
      final store = MemoryGiftAttemptStore();
      expect(await store.remember('slot', 'k-1'), isTrue);
      expect(await store.remember('slot', 'k-2'), isFalse);
      expect(await store.pending('slot'), 'k-1');
      await store.forget('slot');
      expect(await store.remember('slot', 'k-2'), isTrue);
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
    expect(await store.pending('acct-fingerprint|live:42|2'), keys.first,
        reason: 'the key stays written down while the attempt is unsettled');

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
    /* the person comes back: a new sheet, the same room, the same gift */
    await t.pumpWidget(_sheet(store: store, keys: keys, transport: offline));
    await _tapGift(t);
    expect(keys.length, 2);
    expect(keys.last, keys.first,
        reason: 'a new key here would be a second charge for the same tap');
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump();
  });

  testWidgets('a different room is a different attempt, even for the same gift',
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

    await t.pumpWidget(
        _sheet(store: store, keys: keys, transport: offline, postId: '42'));
    await _tapGift(t);
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump();
    await t.pumpWidget(
        _sheet(store: store, keys: keys, transport: offline, postId: '43'));
    await _tapGift(t);
    expect(keys.length, 2);
    expect(keys.last, isNot(keys.first),
        reason: 'another room is another scope, so it gets its own attempt');
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump();
  });

  testWidgets('an unsettled attempt already on record is resumed with its own key',
      (t) async {
    _loadArabic();
    t.view.physicalSize = const Size(360, 780);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final store = MemoryGiftAttemptStore();
    await store.remember('acct-fingerprint|live:42|2', 'someone-elses-key');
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
    /* resuming the attempt is the protection: the same key cannot charge twice, while a fresh key
       would be a second charge for a tap that may already have gone through */
    expect(calls, 1);
    expect(keys.single, 'someone-elses-key');
    expect(await store.pending('acct-fingerprint|live:42|2'), '',
        reason: 'a success settles the attempt and releases the slot');
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump();
  });
}
