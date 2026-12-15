import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/conversation/call_gift_sheet.dart';
import 'package:alsrori_app/utilities/gift_attempt_store.dart';

/// What he meets inside the call gift sheet, once the server has said it has the dedicated call
/// route: one charge per tap even when the answer is unreadable, the site's own sentence when it
/// refuses, and a key that is released only on a settled attempt.
class _Calls {
  _Calls(this.answers);

  final List<Map<String, dynamic>> answers;
  final List<Map<String, dynamic>> bodies = <Map<String, dynamic>>[];

  Future<Map<String, dynamic>> transport(
      String path, Map<String, dynamic> body) async {
    bodies.add(Map<String, dynamic>.from(body));
    if (answers.isEmpty) throw StateError('no answer left');
    final next = answers.removeAt(0);
    if (next['__throw'] == true) throw Exception('socket closed');
    return next;
  }
}

Map<String, dynamic> _catalog() => {
      'statusCode': 200,
      'body': {
        'status': 'success',
        'data': {
          'gifts': [
            {'gift_id': 7, 'name': 'Rose', 'price_formatted': '150 ج.م'},
            {'gift_id': 9, 'name': 'Ring', 'price_formatted': '900 ج.م'},
          ]
        }
      }
    };

Map<String, dynamic> _sent() => {
      'statusCode': 200,
      'body': {
        'status': 'success',
        'data': {
          'gift_name': 'Rose',
          'price_formatted': '150 ج.م',
          'balance_formatted': '850 ج.م',
        }
      }
    };

/// No localization is loaded on purpose: `tr` hands back the key, so the assertions are about the
/// sheet's behaviour rather than the wording of a translation.
Future<void> _pump(
  WidgetTester tester, {
  required _Calls calls,
  MemoryGiftAttemptStore? store,
  Future<String> Function()? marker,
  Future<Map<String, dynamic>> Function(String path)? catalog,
}) async {
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: CallGiftSheet(
        callId: 'c1',
        peerName: 'Sara',
        attemptStore: store ?? MemoryGiftAttemptStore(),
        accountMarker: marker ?? () async => 'acct',
        transport: calls.transport,
        catalog: catalog ?? (_) async => _catalog(),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('an unreadable answer keeps the key, and the next tap sends it',
      (tester) async {
    final calls = _Calls([
      {'__throw': true},
      _sent(),
    ]);
    final store = MemoryGiftAttemptStore();
    await _pump(tester, calls: calls, store: store);

    await tester.tap(find.byKey(const ValueKey('call_gift_7')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('call_gift_notice')), findsOneWidget);
    expect(find.textContaining('did not answer'), findsOneWidget);
    expect(store.held.keys, ['acct|call:c1|7'],
        reason: 'nothing settled, so the key stays');
    final first = calls.bodies.single['event_id'];
    expect(first, isNotEmpty);

    await tester.tap(find.byKey(const ValueKey('call_gift_7')));
    await tester.pumpAndSettle();

    expect(calls.bodies.length, 2);
    expect(calls.bodies[1]['event_id'], first,
        reason: 'one tap, one charge: the retry carries the same key');
    expect(calls.bodies[1].containsKey('wallet_pin'), isFalse,
        reason: 'no PIN was asked for, so none is sent');
    expect(store.held, isEmpty, reason: 'a sent gift releases its key');
    expect(find.textContaining('Gift sent'), findsOneWidget);
  });

  testWidgets('a typed denial is shown in the site\'s words and releases the key',
      (tester) async {
    final calls = _Calls([
      {
        'statusCode': 400,
        'body': {
          'status': 'error',
          'code': 'insufficient_balance',
          'message': 'رصيدك مش كفاية',
        }
      },
    ]);
    final store = MemoryGiftAttemptStore();
    await _pump(tester, calls: calls, store: store);

    await tester.tap(find.byKey(const ValueKey('call_gift_7')));
    await tester.pumpAndSettle();

    expect(find.text('رصيدك مش كفاية'), findsOneWidget);
    expect(store.held, isEmpty,
        reason: 'a pre-debit denial means nothing was charged');
    expect(find.byKey(const ValueKey('call_gift_7')), findsOneWidget,
        reason: 'the sheet stays open so he can top up and press again');
  });

  testWidgets('an uncoded refusal keeps the key: it may have charged',
      (tester) async {
    final calls = _Calls([
      {
        'statusCode': 500,
        'body': {'status': 'error', 'message': 'حصلت مشكلة'}
      },
    ]);
    final store = MemoryGiftAttemptStore();
    await _pump(tester, calls: calls, store: store);

    await tester.tap(find.byKey(const ValueKey('call_gift_7')));
    await tester.pumpAndSettle();

    expect(find.text('حصلت مشكلة'), findsOneWidget);
    expect(store.held.keys, ['acct|call:c1|7']);
  });

  testWidgets('an in-flight answer is not a refusal and keeps the key',
      (tester) async {
    final calls = _Calls([
      {
        'statusCode': 409,
        'body': {'status': 'error', 'message': 'الهدية قيد التنفيذ ||GIFT_IN_FLIGHT'}
      },
    ]);
    final store = MemoryGiftAttemptStore();
    await _pump(tester, calls: calls, store: store);

    await tester.tap(find.byKey(const ValueKey('call_gift_7')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('call_gift_notice')), findsOneWidget);
    expect(store.held.keys, ['acct|call:c1|7']);
    expect(calls.bodies.length, 1, reason: 'nothing is resent on its own');
  });

  testWidgets('the PIN sheet leads to one more attempt on the same key',
      (tester) async {
    final calls = _Calls([
      {
        'statusCode': 400,
        'body': {
          'status': 'error',
          'code': 'gift_pin_required',
          'message': 'أدخل الرقم السري للمحفظة'
        }
      },
      _sent(),
    ]);
    final store = MemoryGiftAttemptStore();
    await _pump(tester, calls: calls, store: store);

    await tester.tap(find.byKey(const ValueKey('call_gift_7')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('gift_pin_field')), findsOneWidget);
    expect(calls.bodies.length, 1, reason: 'the first attempt went without a PIN');

    await tester.enterText(
        find.byKey(const ValueKey('gift_pin_field')), '12345678');
    await tester.tap(find.byKey(const ValueKey('gift_pin_submit')));
    await tester.pumpAndSettle();

    expect(calls.bodies.length, 2);
    expect(calls.bodies[1]['wallet_pin'], '12345678');
    expect(calls.bodies[1]['event_id'], calls.bodies[0]['event_id'],
        reason: 'the PIN is an answer to the same attempt, not a new one');
    expect(store.held, isEmpty);
    expect(find.textContaining('Gift sent'), findsOneWidget);
  });

  testWidgets('cancelling the PIN prompt leaves the key where it was',
      (tester) async {
    final calls = _Calls([
      {
        'statusCode': 400,
        'body': {
          'status': 'error',
          'code': 'gift_pin_required',
          'message': 'أدخل الرقم السري للمحفظة'
        }
      },
    ]);
    final store = MemoryGiftAttemptStore();
    await _pump(tester, calls: calls, store: store);

    await tester.tap(find.byKey(const ValueKey('call_gift_7')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('gift_pin_cancel')));
    await tester.pumpAndSettle();

    expect(calls.bodies.length, 1, reason: 'a cancelled prompt sends nothing');
    expect(store.held.keys, ['acct|call:c1|7'],
        reason: 'the unanswered attempt is still the attempt');
  });

  testWidgets('another unconfirmed gift in the same call blocks a new one',
      (tester) async {
    final calls = _Calls([]);
    final store = MemoryGiftAttemptStore();
    store.held['acct|call:c1|9'] = 'old-key';
    await _pump(tester, calls: calls, store: store);

    await tester.tap(find.byKey(const ValueKey('call_gift_7')));
    await tester.pumpAndSettle();

    expect(calls.bodies, isEmpty, reason: 'nothing is charged while one is open');
    expect(find.textContaining('still unconfirmed'), findsOneWidget);
    expect(store.held.keys, ['acct|call:c1|9'],
        reason: 'the open attempt keeps its key, the new one never gets one');
  });

  testWidgets('nobody signed in means no send and no key', (tester) async {
    final calls = _Calls([]);
    final store = MemoryGiftAttemptStore();
    await _pump(tester, calls: calls, store: store, marker: () async => '');

    await tester.tap(find.byKey(const ValueKey('call_gift_7')));
    await tester.pumpAndSettle();

    expect(calls.bodies, isEmpty);
    expect(store.held, isEmpty);
    expect(find.textContaining('Sign in again'), findsOneWidget);
  });

  testWidgets('a catalog that cannot be read offers no gift to press',
      (tester) async {
    final calls = _Calls([]);
    await _pump(tester, calls: calls,
        catalog: (_) async => throw Exception('offline'));

    expect(find.byKey(const ValueKey('call_gift_unavailable')), findsOneWidget);
    expect(find.byKey(const ValueKey('call_gift_7')), findsNothing);
  });
}
