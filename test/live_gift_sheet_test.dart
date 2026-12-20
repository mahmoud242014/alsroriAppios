import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/screens/feed/live_gift_sheet.dart';
import 'package:alsrori_app/utilities/live_api.dart';
import 'package:alsrori_app/utilities/gift_attempt_store.dart';
import 'package:alsrori_app/utilities/live_gift_send.dart';

/// The sheet's behaviour, which is what he actually meets: a refusal he can read and act on, a gift
/// that stays picked, and a balance that is the site's.
class _FakeSender implements GiftSendPort {
  _FakeSender(this.result);

  final GiftSendResult result;
  int sends = 0;

  @override
  Future<GiftSendResult> send({double? balanceBefore}) async {
    sends++;
    return result;
  }
}

const _gift = LiveGift(
  id: '1',
  name: 'Rose',
  image: '',
  price: 150,
  priceFormatted: '150 ج.م',
);

/// No localization is loaded here on purpose: `tr` then hands back the key, so the test asserts the
/// sheet's behaviour rather than the wording of a translation.
Future<void> _pump(WidgetTester tester, LiveGiftSheet sheet) async {
  await tester.pumpWidget(MaterialApp(home: Scaffold(body: sheet)));
  await tester.pump();
}

/// The sheet's flow is two steps on purpose: a tap on a gift picks it, and the Send bar under the
/// grid is the only thing that spends money. These tests press both, the way a person does.
Future<void> _pick(WidgetTester tester, String id) async {
  await tester.tap(find.byKey(ValueKey('live_gift_$id')));
  await tester.pump();
  await tester.tap(find.byKey(const ValueKey('live_gift_send')));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  testWidgets(
      'a refusal is shown in the site\'s words, the sheet stays, the gift stays picked',
      (tester) async {
    final sender = _FakeSender(const GiftSendResult(
      outcome: GiftSendOutcome.refused,
      message: 'رصيدك مش كفاية',
      balanceText: '20 ج.م',
    ));
    await _pump(
      tester,
      LiveGiftSheet(
        postId: '281',
        attemptStore: MemoryGiftAttemptStore(),
        accountMarker: () async => 'acct',
        gifts: const [_gift],
        balanceText: '20 ج.م',
        balanceRaw: 20,
        senderFor: (_, __, ___) => sender,
      ),
    );

    await _pick(tester, '1');

    expect(find.byKey(const ValueKey('live_gift_notice')), findsOneWidget);
    expect(find.text('رصيدك مش كفاية'), findsOneWidget);
    expect(find.textContaining('Balance'), findsOneWidget,
        reason: 'the sheet is still open, so he can top up and press again');
    expect(find.textContaining('Rose'), findsWidgets,
        reason: 'the gift he picked is still the one in hand');
    expect(sender.sends, 1);
  });

  testWidgets('a success shows the balance the site now reports',
      (tester) async {
    final sender = _FakeSender(const GiftSendResult(
      outcome: GiftSendOutcome.sent,
      balanceText: '850 ج.م',
      chargedText: '150 ج.م',
    ));
    await _pump(
      tester,
      LiveGiftSheet(
        postId: '281',
        attemptStore: MemoryGiftAttemptStore(),
        accountMarker: () async => 'acct',
        gifts: const [_gift],
        balanceText: '1000 ج.م',
        balanceRaw: 1000,
        senderFor: (_, __, ___) => sender,
        walletRefresh: () async => (raw: 850.0, text: '850 ج.م'),
      ),
    );

    await _pick(tester, '1');

    expect(find.text('Balance: 850 ج.م'), findsOneWidget,
        reason: 'the number he sees is the number he has');
    expect(find.byKey(const ValueKey('live_gift_sent')), findsOneWidget);
    expect(find.byKey(const ValueKey('live_gift_notice')), findsNothing);
  });

  testWidgets(
      'an unsettled send locks the rows instead of offering another purchase',
      (tester) async {
    final sender = _FakeSender(const GiftSendResult(
      outcome: GiftSendOutcome.unknown,
      message:
          'The site did not answer. Check your balance before sending again.',
    ));
    await _pump(
      tester,
      LiveGiftSheet(
        postId: '281',
        attemptStore: MemoryGiftAttemptStore(),
        accountMarker: () async => 'acct',
        gifts: const [_gift],
        balanceText: '1000 ج.م',
        balanceRaw: 1000,
        senderFor: (_, __, ___) => sender,
      ),
    );

    await _pick(tester, '1');

    expect(find.byKey(const ValueKey('live_gift_notice')), findsOneWidget);
    /* the tile still picks, but the Send bar is dead while the first attempt is unsettled */
    await tester.tap(find.byKey(const ValueKey('live_gift_1')));
    await tester.pump();
    expect(
        tester.widget<FilledButton>(find.byKey(const ValueKey('live_gift_send'))).onPressed,
        isNull,
        reason: 'no second purchase while the first is unsettled');
    expect(sender.sends, 1);
  });

  testWidgets(
      'the same gift retried keeps its event id, and an unconfirmed gift blocks a different one',
      (tester) async {
    final ids = <String>[];
    final sender = _FakeSender(const GiftSendResult(
      outcome: GiftSendOutcome.refused,
      message: 'رصيدك مش كافي',
    ));
    await _pump(
      tester,
      LiveGiftSheet(
        postId: '281',
        attemptStore: MemoryGiftAttemptStore(),
        accountMarker: () async => 'acct',
        gifts: const [
          _gift,
          LiveGift(
              id: '2',
              name: 'Crown',
              image: '',
              price: 300,
              priceFormatted: '300 ج.م')
        ],
        balanceText: '20 ج.م',
        balanceRaw: 20,
        senderFor: (gift, eventId, pin) {
          ids.add('${gift.id}:$eventId');
          return sender;
        },
      ),
    );
    await _pick(tester, '1');
    await _pick(tester, '1');
    expect(ids.length, 2);
    final first = ids[0].split(':')[1];
    final second = ids[1].split(':')[1];
    expect(second, first,
        reason: 'an explicit retry of the same gift reuses the key');
    expect(first, isNotEmpty);
    /* this refusal carried no code, so the attempt is unresolved and a different gift must not
       quietly become a new charge beside it */
    await _pick(tester, '2');
    expect(ids.length, 2,
        reason: 'nothing is sent while another gift here is unconfirmed');
    expect(find.textContaining('still unconfirmed'), findsOneWidget);
    expect(ids[1].split(':')[1], isNotEmpty);
  });

  testWidgets('the price shown is the site\'s formatted string',
      (tester) async {
    await _pump(
      tester,
      const LiveGiftSheet(
          postId: '281', gifts: [_gift], balanceText: '1000 ج.م'),
    );
    expect(find.text('150 ج.م'), findsOneWidget);
    expect(find.text('150'), findsNothing,
        reason: 'the app does not format money itself');
  });
}
