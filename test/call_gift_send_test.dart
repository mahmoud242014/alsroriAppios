import 'dart:async';
import 'package:alsrori_app/utilities/call_gift_route.dart';
import 'package:alsrori_app/utilities/call_gift_send.dart';
import 'package:alsrori_app/utilities/gift_pin.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _ok(Object? data) => {
      'statusCode': 200,
      'body': {'status': 'success', 'data': data},
    };

Map<String, dynamic> _asked(String code,
        {String said = '', int attempts = 3}) =>
    {
      'statusCode': 400,
      'body': {
        'status': 'error',
        'code': code,
        'message': '$said||$code',
        'data': {'attempts_left': attempts},
      },
    };

void main() {
  group('the capability gate', _routeTests);

  test('the first in-call gift goes bare, with its own key and the call id',
      () async {
    final sent = <Map<String, dynamic>>[];
    final sender = CallGiftSender(
      callId: '9188',
      giftId: '7',
      idempotencyKey: 'k-1',
      transport: (path, body) async {
        sent.add(body);
        return _ok({
          'balance_formatted': '40.00',
          'price_formatted': '-12.00',
          'gift_name': 'Crown'
        });
      },
    );
    final result = await sender.send();
    expect(result.outcome, CallGiftOutcome.sent);
    expect(result.giftName, 'Crown');
    expect(result.balanceText, '40.00');
    expect(result.chargedText, '-12.00');
    expect(sent.single['call_id'], '9188');
    expect(sent.single['gift_id'], '7');
    expect(sent.single[callGiftIdempotencyField], 'k-1');
    expect(sent.single.containsKey('wallet_pin'), isFalse,
        reason: 'the site asks; the app does not volunteer a PIN');
  });

  test(
      'a PIN retry reuses the same key, so a lost answer cannot become a second charge',
      () async {
    final sent = <Map<String, dynamic>>[];
    final sender = CallGiftSender(
      callId: '9188',
      giftId: '7',
      idempotencyKey: 'k-1',
      transport: (path, body) async {
        sent.add(body);
        return body['wallet_pin'] == '12345678'
            ? _ok({'balance_formatted': '40.00'})
            : _asked('GIFT_PIN_REQUIRED');
      },
    );
    final first = await sender.send();
    expect(first.outcome, CallGiftOutcome.refused);
    expect(first.pinChallenge!.kind, GiftPinKind.required);
    final retry = await sender.send(walletPin: '12345678');
    expect(retry.outcome, CallGiftOutcome.sent);
    expect(sent, hasLength(2));
    expect(sent.last[callGiftIdempotencyField],
        sent.first[callGiftIdempotencyField]);
    expect(sent.last['wallet_pin'], '12345678');
    expect(sent.first.containsKey('wallet_pin'), isFalse);
  });

  test('a wrong PIN and an account with no PIN are told apart', () async {
    Future<CallGiftResult> ask(String code) => CallGiftSender(
          callId: '1',
          giftId: '2',
          idempotencyKey: 'k-2',
          transport: (p, b) async => _asked(code, said: 'الرمز غير صحيح '),
        ).send();
    final wrong = await ask('GIFT_PIN_INVALID');
    expect(wrong.pinChallenge!.kind, GiftPinKind.invalid);
    expect(wrong.pinChallenge!.message, 'الرمز غير صحيح');
    final none = await ask('NO_PIN');
    expect(none.pinChallenge!.kind, GiftPinKind.noPin);
  });

  test('an answer that never arrived is unknown, and nothing retries it',
      () async {
    var calls = 0;
    final sender = CallGiftSender(
      callId: '1',
      giftId: '2',
      idempotencyKey: 'k-3',
      transport: (p, b) async {
        calls++;
        throw Exception('offline');
      },
    );
    final result = await sender.send();
    expect(result.outcome, CallGiftOutcome.unknown);
    expect(result.canTryAgain, isFalse,
        reason: 'an unknown charge is not retryable on its own');
    expect(calls, 1, reason: 'one attempt, no automatic second request');
    expect(result.idempotencyKey, 'k-3');
  });

  test('a sender with no route wired refuses to pretend it sent anything',
      () async {
    final sender =
        CallGiftSender(callId: '1', giftId: '2', idempotencyKey: 'k-4');
    final result = await sender.send();
    expect(result.outcome, CallGiftOutcome.unknown);
    expect(result.isSent, isFalse);
  });

  test(
      'a refusal with no sentence and no code is unknown, never a silent success',
      () async {
    final sender = CallGiftSender(
      callId: '1',
      giftId: '2',
      idempotencyKey: 'k-5',
      transport: (p, b) async =>
          const {'statusCode': 500, 'body': <String, dynamic>{}},
    );
    final result = await sender.send();
    expect(result.outcome, CallGiftOutcome.unknown);
    expect(result.isSent, isFalse);
  });
}

void _routeTests() {
  final original = callGiftCapability;
  tearDown(() => callGiftCapability = original);

  test('the dedicated route is used only when the server says it has it',
      () async {
    callGiftCapability = () async => false;
    expect(await CallGiftRoute.dedicated(), isFalse);
    callGiftCapability = () async => true;
    expect(await CallGiftRoute.dedicated(), isTrue);
    /* a capability that never answers is not a yes either, and the gate must not hang on it */
    callGiftCapability = () => Completer<bool>().future;
    expect(await CallGiftRoute.dedicated(), isFalse,
        reason: 'a capability that does not answer is not a yes');
  });

  test('an unknown answer on the dedicated route is never retried or re-routed',
      () async {
    var requests = 0;
    final result = await CallGiftRoute.send(
      callId: '9188',
      giftId: '7',
      eventId: 'k-9',
      transport: (path, body) async {
        requests++;
        throw Exception('offline');
      },
    );
    expect(result.outcome, CallGiftOutcome.unknown);
    expect(result.idempotencyKey, 'k-9');
    expect(requests, 1,
        reason: 'no second request, on this route or any other');
  });

  test(
      'a PIN question on the dedicated route is handed back, not retried blindly',
      () async {
    var requests = 0;
    final result = await CallGiftRoute.send(
      callId: '9188',
      giftId: '7',
      eventId: 'k-10',
      transport: (path, body) async {
        requests++;
        return {
          'statusCode': 400,
          'body': {
            'status': 'error',
            'code': 'GIFT_PIN_REQUIRED',
            'message': 'ادخل رمز المحفظة||GIFT_PIN_REQUIRED'
          },
        };
      },
    );
    expect(requests, 1);
    expect(CallGiftRoute.pinAsked(result)!.kind, GiftPinKind.required);
  });

  test('the old sheet is kept unless the server said it has the route', () {
    expect(callGiftEntryFor(dedicated: false, callId: '9188'),
        CallGiftEntry.existing);
    expect(callGiftEntryFor(dedicated: true, callId: ''),
        CallGiftEntry.existing,
        reason: 'a call the site gave no id cannot be scoped on that route');
    expect(callGiftEntryFor(dedicated: true, callId: '9188'),
        CallGiftEntry.dedicated);
  });
}
