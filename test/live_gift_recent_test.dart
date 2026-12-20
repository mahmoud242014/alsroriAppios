import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/screens/feed/live_gift_sheet.dart';
import 'package:alsrori_app/utilities/gift_attempt_store.dart';
import 'package:alsrori_app/utilities/live_api.dart';
import 'package:alsrori_app/utilities/live_api.dart';
import 'package:alsrori_app/utilities/live_gift_send.dart';

class _Sent implements GiftSendPort {
  int sends = 0;
  @override
  Future<GiftSendResult> send({double? balanceBefore}) async {
    sends++;
    return const GiftSendResult(outcome: GiftSendOutcome.sent, balanceText: '95 ج.م');
  }
}

const _gifts = [
  LiveGift(id: '1', name: 'Rose', image: '', price: 5, priceFormatted: '5 ج.م'),
  LiveGift(id: '2', name: 'Crown', image: '', price: 50, priceFormatted: '50 ج.م'),
];

Future<void> _pump(WidgetTester t, {required List<String> seed, required List<List<String>> writes, GiftSendPort? sender}) async {
  await t.pumpWidget(MaterialApp(
    home: Scaffold(
      body: LiveGiftSheet(
        postId: '42',
        gifts: _gifts,
        balanceText: '100 ج.م',
        balanceRaw: 100,
        attemptStore: MemoryGiftAttemptStore(),
        accountMarker: () async => 'acct',
        recentRead: () async => seed,
        walletRefresh: () async => (raw: 95.0, text: '95 ج.م'),
        recentWrite: (ids) async => writes.add(List<String>.from(ids)),
        senderFor: (_, __, ___) => sender ?? _Sent(),
      ),
    ),
  ));
  await t.pump();
  await t.pump();
}

void main() {
  testWidgets('with no history the frequent row draws nothing', (t) async {
    await _pump(t, seed: const [], writes: []);
    expect(find.byKey(const ValueKey('live_gift_recent')), findsNothing,
        reason: 'no invented frequent gifts: no history, no row');
  });

  testWidgets('the frequent row shows the gifts this person actually sent', (t) async {
    await _pump(t, seed: const ['2', '1'], writes: []);
    expect(find.byKey(const ValueKey('live_gift_recent')), findsOneWidget);
    expect(find.byKey(const ValueKey('live_gift_recent_2')), findsOneWidget);
    expect(find.byKey(const ValueKey('live_gift_recent_1')), findsOneWidget);
  });

  testWidgets('a chip picks the gift in the grid, so the send bar follows it', (t) async {
    final writes = <List<String>>[];
    await _pump(t, seed: const ['2'], writes: writes);
    await t.tap(find.byKey(const ValueKey('live_gift_recent_2')));
    await t.pump();
    expect(find.textContaining('Crown'), findsWidgets);
    expect(t.widget<FilledButton>(find.byKey(const ValueKey('live_gift_send'))).onPressed, isNotNull);
  });

  testWidgets('Edit hides a chip on this device, and hides it only', (t) async {
    SharedPreferences.setMockInitialValues({});
    final writes = <List<String>>[];
    await _pump(t, seed: const ['2', '1'], writes: writes);
    await t.tap(find.byKey(const ValueKey('live_gift_recent_edit')));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('live_gift_recent_2')));
    await t.pump();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList('live_gift_hidden'), contains('2'),
        reason: 'hiding is a device preference, not a change to the site list');
    expect(writes, isEmpty, reason: 'the site list is never rewritten by Edit');
    /* it comes back when the person asks for it again in the same edit */
    await t.tap(find.byKey(const ValueKey('live_gift_recent_2')));
    await t.pump();
    expect(prefs.getStringList('live_gift_hidden'), isNot(contains('2')));
    /* and out of Edit mode the hidden one is gone from the row */
    await t.tap(find.byKey(const ValueKey('live_gift_recent_edit')));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('live_gift_recent_edit')));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('live_gift_recent_2')));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('live_gift_recent_edit')));
    await t.pump();
    expect(find.byKey(const ValueKey('live_gift_recent_2')), findsNothing,
        reason: 'a hidden chip is not drawn outside Edit');
  });

  testWidgets('a sent gift becomes the newest entry', (t) async {
    final writes = <List<String>>[];
    await _pump(t, seed: const ['2'], writes: writes);
    await t.tap(find.byKey(const ValueKey('live_gift_1')));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('live_gift_send')));
    for (var i = 0; i < 20 && writes.isEmpty; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }
    expect(writes, isNotEmpty, reason: 'a sent gift is remembered');
    expect(writes.last.first, '1');
    expect(writes.last, contains('2'));
  });

  testWidgets('the site list wins when it is populated, in its order', (t) async {
    SharedPreferences.setMockInitialValues({});
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: LiveGiftSheet(
          postId: '42',
          gifts: _gifts,
          balanceText: '100 ج.م',
          siteRecentIds: const ['2', '1'],
          recentRead: () async => const ['1', '2'],
          attemptStore: MemoryGiftAttemptStore(),
          accountMarker: () async => 'acct',
        ),
      ),
    ));
    await t.pump();
    await t.pump();
    final chips = t.widgetList<GestureDetector>(find.byType(GestureDetector)).length;
    expect(chips, greaterThan(0));
    /* the first chip in the row is the site's first, not the device's */
    final row = find.byKey(const ValueKey('live_gift_recent'));
    expect(row, findsOneWidget);
    final first = t.getTopLeft(find.byKey(const ValueKey('live_gift_recent_2')));
    final second = t.getTopLeft(find.byKey(const ValueKey('live_gift_recent_1')));
    expect(first.dx, lessThan(second.dx),
        reason: 'the site first entry is the row\'s first chip');
  });

  testWidgets('an empty site list falls back to the device history', (t) async {
    SharedPreferences.setMockInitialValues({});
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: LiveGiftSheet(
          postId: '42',
          gifts: _gifts,
          balanceText: '100 ج.م',
          siteRecentIds: const [],
          recentRead: () async => const ['1'],
          attemptStore: MemoryGiftAttemptStore(),
          accountMarker: () async => 'acct',
        ),
      ),
    ));
    await t.pump();
    await t.pump();
    expect(find.byKey(const ValueKey('live_gift_recent_1')), findsOneWidget);
    expect(find.byKey(const ValueKey('live_gift_recent_2')), findsNothing);
  });

  testWidgets('an older server with no my_frequent at all reads as empty', (t) async {
    /* exactly what an older answer carries: gifts and wallet, no my_frequent key */
    final older = <String, dynamic>{
      'gifts': [
        {'gift_id': '1', 'name': 'Rose', 'price': 5},
      ],
      'wallet': {'balance': '100.00'},
      'currency': 'ج.م',
    };
    final (gifts, wallet, currency, frequent) = LiveApi.parseGifts(older);
    expect(gifts.length, 1);
    expect(wallet['balance'], '100.00');
    expect(currency, 'ج.م');
    expect(frequent, isEmpty);
  });
}
