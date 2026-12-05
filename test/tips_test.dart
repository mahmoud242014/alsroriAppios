import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/providers/feed_provider.dart';
import 'package:alsrori_app/screens/feed/money_gifts.dart';
import 'package:alsrori_app/screens/feed/profile_screen.dart';
import 'package:alsrori_app/screens/feed/tips_sheet.dart';
import 'support/highlights_stub.dart';

Map<String, dynamic> ok(Map d) => {'statusCode': 200, 'body': {'status': 'success', 'data': d}};

void main() {
  setUp(() => stubHighlights());
  test('release switch is off in this build', () => expect(kTipsUiReleased, isFalse));

  testWidgets('profile: tip button hidden even with the server flag on', (t) async {
    const other = {'user_id': 9, 'user_name': 'x', 'user_fullname': 'X Y', 'friends_count': 0, 'friendship': 'add', 'following': 'follow'};
    t.view.physicalSize = const Size(1200, 3000);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
      key: UniqueKey(),
      overrides: [
        profileProvider.overrideWith((ref, u) async => {'profile': other, 'posts': [], 'has_more': false}),
        moneyStatusProvider.overrideWith((ref) async => const MoneyStatus(tips: true)),
      ],
      child: const MaterialApp(home: ProfileScreen(username: 'x')),
    ));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('profile-send-tip')), findsNothing);
  });

  testWidgets('sheet: off/unreadable closed; limits; unknown keeps id; 400 text; success pops', (t) async {
    final ids = <String>[];
    var mode = 'unknown';
    var status = 'on';
    tipsApi = (endpoint, {method = 'GET', body}) async {
      if (endpoint == 'feed/tips/status') {
        if (status == 'fail') return {'statusCode': 403, 'body': {'message': 'This feature is not available yet'}};
        return ok({'tips_app_enabled': 1, 'tips_enabled': 1, 'min': 10, 'max': 100, 'pin_set': 1});
      }
      ids.add('${body!['event_id']}');
      if (mode == 'unknown') return {'statusCode': 500, 'body': {}};
      if (mode == '400') return {'statusCode': 400, 'body': {'status': 'error', 'message': "This user can't receive tips"}};
      return ok({'balance': 5, 'amount': 20, 'to_user_id': 9});
    };
    t.view.physicalSize = const Size(900, 2400);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    Future<void> open() async {
      await t.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (c) => TextButton(onPressed: () => showModalBottomSheet(context: c, isScrollControlled: true, builder: (_) => const TipSheet(to: {'user_id': 9, 'user_fullname': 'Sam'})), child: const Text('go'))))));
      await t.tap(find.text('go'));
      await t.pumpAndSettle();
    }

    status = 'fail';
    await open();
    expect(find.byKey(const Key('tip_off')), findsOneWidget);
    expect(find.byKey(const Key('tip_go')), findsNothing);
    Navigator.of(t.element(find.byType(TipSheet))).pop();
    await t.pumpAndSettle();
    status = 'on';
    await open();
    Future<void> go(String amt) async {
      await t.enterText(find.byKey(const Key('tip_amount')), amt);
      await t.enterText(find.byKey(const Key('tip_pin')), '12345678');
      await t.tap(find.byKey(const Key('tip_go')));
      await t.pumpAndSettle();
    }

    await go('5');
    expect(ids, isEmpty); /* below min: nothing sent */
    await go('500');
    expect(ids, isEmpty);
    await go('20');
    await t.tap(find.byKey(const Key('tip_confirm')));
    await t.pumpAndSettle();
    expect(ids.length, 1);
    expect(find.byKey(const Key('tip_err')), findsOneWidget);
    await t.enterText(find.byKey(const Key('tip_pin')), '12345678');
    await t.tap(find.byKey(const Key('tip_go')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('tip_confirm')));
    await t.pumpAndSettle();
    expect(ids.length, 2);
    expect(ids[1], ids[0]); /* explicit retry reuses the id */
    mode = '400';
    await t.enterText(find.byKey(const Key('tip_pin')), '12345678');
    await t.tap(find.byKey(const Key('tip_go')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('tip_confirm')));
    await t.pumpAndSettle();
    expect(find.text("This user can't receive tips"), findsOneWidget);
    mode = 'ok';
    await t.enterText(find.byKey(const Key('tip_pin')), '12345678');
    await t.tap(find.byKey(const Key('tip_go')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('tip_confirm')));
    await t.pumpAndSettle();
    expect(ids.length, 4);
    expect(ids[3] == ids[2], isFalse); /* new id after a refusal */
    expect(find.byType(TipSheet), findsNothing);
  });
}
