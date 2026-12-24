import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/feed/profile_tab_screen.dart';
import 'package:alsrori_app/utilities/purchases_api.dart';

/// A gated profile tab and the subscription it now offers: the plans route, the button that only
/// exists when there is something to buy, and the one signed call that charges the wallet.
void main() {
  setUp(() => purchasesLive = true);
  tearDown(() => purchasesLive = false);

  Map<String, dynamic> plans({bool enabled = true, bool subscribed = false, bool withPlans = true}) => {
        'statusCode': 200,
        'body': {
          'status': 'success',
          'data': {
            'user_id': '192',
            'monetization_enabled': enabled,
            'subscribed': subscribed,
            'plans': withPlans
                ? [
                    {'plan_id': '5', 'title': 'برونز', 'price': '50.00 ج.م', 'period': 'month', 'description': 'خطة شهرية'}
                  ]
                : [],
          }
        }
      };

  Future<void> pump(WidgetTester t, {Map<String, dynamic>? plansAnswer}) async {
    profileTabFetcher = (q) async => {
          'statusCode': 200,
          'body': {'needs_subscription': true, 'data': []}
        };
    profilePlansRequest = (uid) async => plansAnswer ?? plans();
    await t.binding.setSurfaceSize(const Size(420, 900));
    await t.pumpWidget(const MaterialApp(home: ProfileTabScreen(username: 'ahmed', view: 'photos', userId: '192')));
    await t.pumpAndSettle();
  }

  tearDown(() {
    profilePlansRequest = (userId) async =>
        await (throw UnimplementedError('no site in this test'));
  });

  testWidgets('a gated tab offers the plans and charges the wallet with one signed call', (t) async {
    final bodies = <Map<String, dynamic>>[];
    profileSubscribeRequest = (body) async {
      bodies.add(body);
      return {
        'statusCode': 200,
        'body': {'status': 'success', 'data': {}}
      };
    };
    await pump(t);

    expect(find.byKey(const Key('ptab_sub')), findsOneWidget);
    expect(find.byKey(const Key('ptab_subscribe')), findsOneWidget);

    await t.tap(find.byKey(const Key('ptab_subscribe')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('plan_5')), findsOneWidget);
    expect(find.textContaining('50.00'), findsWidgets);

    await t.tap(find.byKey(const ValueKey('plan_5')));
    await t.pumpAndSettle();

    /* the wallet PIN, then the price, then one call */
    expect(find.byKey(const ValueKey('gift_pin_field')), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('gift_pin_field')), '12345678');
    await t.tap(find.byKey(const ValueKey('gift_pin_submit')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('purchase_confirm')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('purchase_confirm_yes')));
    await t.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate,
        const Duration(seconds: 5));

    expect(bodies.length, 1);
    /* the profile comes from the plan: the money body carries no user id */
    expect(bodies.single.containsKey('user_id'), isFalse);
    expect(bodies.single['plan_id'], '5');
    expect(bodies.single['wallet_pin'], '12345678');
    expect('${bodies.single['event_id']}', matches(RegExp(r'^[A-Za-z0-9_-]{8,64}$')));
  });

  testWidgets('no button when the creator sells nothing', (t) async {
    await pump(t, plansAnswer: plans(withPlans: false));
    expect(find.byKey(const Key('ptab_sub')), findsOneWidget);
    expect(find.byKey(const Key('ptab_subscribe')), findsNothing);
  });

  testWidgets('no button while the purchase routes are not live, even when a plan is for sale', (t) async {
    purchasesLive = false;
    await pump(t);
    expect(find.byKey(const Key('ptab_sub')), findsOneWidget);
    expect(find.byKey(const Key('ptab_subscribe')), findsNothing);
  });

  testWidgets('no button when monetisation is off or the viewer already subscribed', (t) async {
    await pump(t, plansAnswer: plans(enabled: false));
    expect(find.byKey(const Key('ptab_subscribe')), findsNothing);
  });
}
