import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/live_gift_send.dart';

/// The gift send, tested against the site's answer shapes rather than against a live wallet.
///
/// The refusal path is proved here without spending a penny: the fixture is the shape the site
/// sends when it refuses - HTTP 200 with `{"status":"error","message":...}` - which is exactly the
/// shape that used to read as a success.
void main() {
  Map<String, dynamic> answer(int code, Map<String, dynamic> body) =>
      <String, dynamic>{'statusCode': code, 'body': body};

  test('the send carries the event id the site claims before charging', () async {
    Map<String, dynamic>? sent;
    final sender = LiveGiftSender(
      postId: '281',
      giftId: '9',
      eventId: 'evt-abc-123',
      transport: (path, body) async {
        sent = body;
        return answer(200, <String, dynamic>{
          'status': 'success',
          'data': <String, dynamic>{'balance_formatted': '850 ج.م'},
        });
      },
    );
    await sender.send(balanceBefore: 1000);
    expect(sent?['post_id'], '281');
    expect(sent?['gift_id'], '9');
    expect(sent?['event_id'], 'evt-abc-123',
        reason: 'the same word the in-call path uses, so the site reads one key');
  });

  test('the send names the tile it was aimed at', () async {
    Map<String, dynamic>? sent;
    final sender = LiveGiftSender(
      postId: '281',
      giftId: '9',
      targetUid: '77',
      transport: (path, body) async {
        sent = body;
        return answer(200, <String, dynamic>{
          'status': 'success',
          'data': <String, dynamic>{'balance_formatted': '850 ج.م'},
        });
      },
    );
    await sender.send(balanceBefore: 1000);
    expect(sent?['target_uid'], '77',
        reason: 'the site credits the person the gift was aimed at, not the room');
  });

  test('with no tile named the send leaves the target to the site', () async {
    Map<String, dynamic>? sent;
    final sender = LiveGiftSender(
      postId: '281',
      giftId: '9',
      transport: (path, body) async {
        sent = body;
        return answer(200, <String, dynamic>{
          'status': 'success',
          'data': <String, dynamic>{'balance_formatted': '850 ج.م'},
        });
      },
    );
    await sender.send(balanceBefore: 1000);
    expect(sent?.containsKey('target_uid'), isFalse,
        reason: 'no tile means the room host, which is the site\'s own default');
  });

  test('a refusal arrives in the site\'s own words and offers another try', () async {
    final sender = LiveGiftSender(
      postId: '281',
      giftId: '9',
      transport: (path, body) async => answer(200, <String, dynamic>{
        'status': 'error',
        'message': 'رصيدك مش كفاية',
      }),
    );
    final r = await sender.send(balanceBefore: 150);
    expect(r.outcome, GiftSendOutcome.refused);
    expect(r.message, 'رصيدك مش كفاية', reason: 'his language, from the site, not the app');
    expect(r.canTryAgain, isTrue);
  });

  test('a success carries the balance the site formatted', () async {
    final sender = LiveGiftSender(
      postId: '281',
      giftId: '9',
      transport: (path, body) async => answer(200, <String, dynamic>{
        'status': 'success',
        'data': <String, dynamic>{
          'balance': 850,
          'balance_formatted': '850 ج.م',
          'price_formatted': '150 ج.م',
        },
      }),
    );
    final r = await sender.send(balanceBefore: 1000);
    expect(r.outcome, GiftSendOutcome.sent);
    expect(r.balanceText, '850 ج.م');
    expect(r.chargedText, '150 ج.م');
  });

  test('an answer that never arrives is settled by the wallet, not by guessing', () async {
    var walletCalls = 0;
    final sender = LiveGiftSender(
      postId: '281',
      giftId: '9',
      transport: (path, body) async => throw Exception('connection reset'),
      wallet: () async {
        walletCalls++;
        /* the money left: the site charged even though the answer was lost */
        return (raw: 850.0, text: '850 ج.م');
      },
    );
    final r = await sender.send(balanceBefore: 1000);
    expect(walletCalls, 1);
    expect(r.outcome, GiftSendOutcome.sent, reason: 'a charge that landed is not a retry');
    expect(r.balanceText, '850 ج.م');
  });

  test('an answer that never arrives and a wallet that did not move is safe to retry', () async {
    final sender = LiveGiftSender(
      postId: '281',
      giftId: '9',
      transport: (path, body) async => throw Exception('timeout'),
      wallet: () async => (raw: 1000.0, text: '1000 ج.م'),
    );
    final r = await sender.send(balanceBefore: 1000);
    expect(r.outcome, GiftSendOutcome.notSent);
    expect(r.canTryAgain, isTrue);
    expect(r.message, isNotEmpty);
  });

  test('an unsettled send is not offered as a second purchase', () async {
    final sender = LiveGiftSender(
      postId: '281',
      giftId: '9',
      transport: (path, body) async => throw Exception('timeout'),
      wallet: () async => throw Exception('offline'),
    );
    final r = await sender.send(balanceBefore: 1000);
    expect(r.outcome, GiftSendOutcome.unknown);
    expect(r.canTryAgain, isFalse);
  });

  test('a second tap while the first is in flight never sends twice', () async {
    var sends = 0;
    final gate = <void Function()>[];
    final sender = LiveGiftSender(
      postId: '281',
      giftId: '9',
      transport: (path, body) async {
        sends++;
        /* hold the first answer until the second attempt has been made */
        await Future<void>.delayed(const Duration(milliseconds: 20));
        return answer(200, <String, dynamic>{
          'status': 'success',
          'data': <String, dynamic>{'balance': 850, 'balance_formatted': '850 ج.م'},
        });
      },
    );
    final first = sender.send(balanceBefore: 1000);
    final second = await sender.send(balanceBefore: 1000);
    final firstResult = await first;
    expect(sends, 1, reason: 'one gift, one purchase');
    expect(second.outcome, GiftSendOutcome.unknown);
    expect(firstResult.outcome, GiftSendOutcome.sent);
    gate.clear();
  });

  test('the raw HTTP failure with a site message is a refusal, not a mystery', () async {
    final sender = LiveGiftSender(
      postId: '281',
      giftId: '9',
      transport: (path, body) async => answer(200, <String, dynamic>{
        'status': 'error',
        'message': 'الجيف مش متاح',
      }),
    );
    final r = await sender.send(balanceBefore: 100);
    expect(r.outcome, GiftSendOutcome.refused);
    expect(r.message, 'الجيف مش متاح');
  });
}
