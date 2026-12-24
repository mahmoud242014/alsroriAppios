import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/packages_api.dart';
import 'package:alsrori_app/widgets/purchase_sheet.dart';

/// The wallet purchase sheet on its own: the PIN, the price, and one signed call per attempt.
/// The three routes it fronts are not live yet, so every call here is a fake and the point of the
/// test is the body the app sends and the states the viewer sees.

class _Host extends StatefulWidget {
  const _Host({required this.onBuy, required this.ask});

  final Future<PurchaseResult> Function(BuildContext context) onBuy;
  final PurchaseAsk ask;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  PurchaseResult? _result;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          FilledButton(
            key: const ValueKey('buy'),
            onPressed: () async {
              final r = await widget.onBuy(context);
              if (mounted) setState(() => _result = r);
            },
            child: const Text('Buy'),
          ),
          if (_result != null)
            Text(
              _result!.cancelled ? 'cancelled' : (_result!.ok ? 'ok' : 'refused'),
              key: const ValueKey('result'),
            ),
        ]),
      ),
    );
  }
}

const _ask = PurchaseAsk(
  itemName: 'The Godfather',
  itemLabel: 'Movie',
  priceFormatted: '30.00 ج.م',
  balanceFormatted: '150.00 ج.م',
  balance: 150,
  price: 30,
);

Future<void> _pump(WidgetTester t, Future<PurchaseResult> Function(BuildContext) onBuy) async {
  await t.pumpWidget(MaterialApp(home: _Host(ask: _ask, onBuy: onBuy)));
}

void main() {
  testWidgets('the PIN, then the price and the balance after, then one signed call', (t) async {
    final pins = <String>[];
    final events = <String>[];
    await _pump(t, (context) => runWalletPurchase(
          context,
          ask: _ask,
          send: (pin, eventId) async {
            pins.add(pin);
            events.add(eventId);
            return {
              'statusCode': 200,
              'body': {
                'status': 'success',
                'data': {'balance_formatted': '120.00 ج.م'}
              }
            };
          },
        ));

    await t.tap(find.byKey(const ValueKey('buy')));
    await t.pumpAndSettle();

    /* the wallet PIN sheet, in the purchase's own words */
    expect(find.byKey(const ValueKey('gift_pin_field')), findsOneWidget);
    expect(find.textContaining('The Godfather'), findsWidgets);
    await t.enterText(find.byKey(const ValueKey('gift_pin_field')), '12345678');
    await t.tap(find.byKey(const ValueKey('gift_pin_submit')));
    await t.pumpAndSettle();

    /* then the confirmation, with the price and what the wallet holds afterwards */
    expect(find.byKey(const ValueKey('purchase_confirm')), findsOneWidget);
    expect(find.textContaining('30.00 ج.م'), findsWidgets);
    expect(find.textContaining('120.00 ج.م'), findsWidgets, reason: 'balance after 150 - 30');

    await t.tap(find.byKey(const ValueKey('purchase_confirm_yes')));
    await t.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate,
        const Duration(seconds: 5));

    expect(pins, ['12345678']);
    expect(events.length, 1);
    expect(events.single, matches(RegExp(r'^[A-Za-z0-9_-]{8,64}$')));
    expect(find.byKey(const ValueKey('result')), findsOneWidget);
    expect(find.text('ok'), findsOneWidget);
  });

  testWidgets('closing the PIN sheet sends nothing and changes nothing', (t) async {
    var called = false;
    await _pump(t, (context) => runWalletPurchase(
          context,
          ask: _ask,
          send: (pin, eventId) async {
            called = true;
            return {'statusCode': 200, 'body': {'status': 'success'}};
          },
        ));

    await t.tap(find.byKey(const ValueKey('buy')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('gift_pin_field')), findsOneWidget);

    /* the sheet's own dismiss: the barrier, the way a viewer closes it */
    await t.tapAt(const Offset(20, 20));
    await t.pumpAndSettle();

    expect(called, isFalse);
    expect(find.text('cancelled'), findsOneWidget);
  });

  testWidgets('a wrong PIN asks for it again and never sends the purchase', (t) async {
    final pins = <String>[];
    await _pump(t, (context) => runWalletPurchase(
          context,
          ask: _ask,
          send: (pin, eventId) async {
            pins.add(pin);
            /* the site's own shape: the code rides at the end of the message after || */
            return {
              'statusCode': 400,
              'body': {'status': 'error', 'message': 'الرقم السري غير صحيح||PIN_WRONG'}
            };
          },
        ));

    await t.tap(find.byKey(const ValueKey('buy')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('gift_pin_field')), '00000000');
    await t.tap(find.byKey(const ValueKey('gift_pin_submit')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('purchase_confirm_yes')));
    await t.pumpAndSettle();

    /* the site's own sentence, then the PIN sheet again rather than a dead end */
    expect(find.textContaining('الرقم السري غير صحيح'), findsOneWidget);
    expect(find.byKey(const ValueKey('gift_pin_field')), findsOneWidget);
    expect(pins, ['00000000']);
  });

  testWidgets('a refusal without enough money shows the site sentence and stops', (t) async {
    var calls = 0;
    await _pump(t, (context) => runWalletPurchase(
          context,
          ask: _ask,
          send: (pin, eventId) async {
            calls++;
            return {
              'statusCode': 400,
              'body': {'status': 'error', 'message': 'رصيد المحفظة لا يكفي||INSUFFICIENT_BALANCE'}
            };
          },
        ));

    await t.tap(find.byKey(const ValueKey('buy')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('gift_pin_field')), '12345678');
    await t.tap(find.byKey(const ValueKey('gift_pin_submit')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('purchase_confirm_yes')));
    await t.pumpAndSettle();

    expect(calls, 1);
    expect(find.text('refused'), findsOneWidget);
    expect(purchaseRefusalText(const SubscribeOutcome(code: 'INSUFFICIENT_BALANCE', message: 'رصيد المحفظة لا يكفي')),
        'رصيد المحفظة لا يكفي');
  });
}
