import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/screens/settings/account_security_screen.dart';

void main() {
  late List<MapEntry<String, Map<String, dynamic>>> writes;
  Map<String, dynamic> state = {};

  setUp(() {
    writes = [];
    state = {
      'account': {'user_name': 'mahmoud', 'user_email': 'm@example.com', 'user_phone': '+201000000000'},
      'security': {'two_factor_enabled': 0},
    };
    accountReader = () async => state;
    accountWriter = (endpoint, body) async {
      writes.add(MapEntry(endpoint, body));
      return {
        'statusCode': 200,
        'body': {'status': 'success', 'data': <String, dynamic>{}}
      };
    };
  });

  Future<void> pump(WidgetTester t) async {
    t.view.physicalSize = const Size(900, 1600);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(const MaterialApp(home: AccountSecurityScreen()));
    await t.pumpAndSettle();
  }

  testWidgets('a username change posts the section and the current password', (t) async {
    await pump(t);
    expect(find.text('mahmoud'), findsOneWidget);
    await t.tap(find.byKey(const Key('acct_row_username')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('acct_username')), 'mahmoud2');
    await t.tap(find.byKey(const Key('acct_username_ok')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('acct_username_password')), 'secret123');
    await t.tap(find.byKey(const Key('acct_username_password_ok')));
    await t.pumpAndSettle();
    expect(writes.length, 1);
    expect(writes.first.key, 'feed/settings/account');
    expect(writes.first.value['section'], 'username');
    expect(writes.first.value['user_name'], 'mahmoud2');
    expect(writes.first.value['current_password'], 'secret123');
  });

  testWidgets('a site without the route says so instead of pretending to save', (t) async {
    accountWriter = (endpoint, body) async {
      writes.add(MapEntry(endpoint, body));
      return {'statusCode': 404, 'body': null};
    };
    await pump(t);
    await t.tap(find.byKey(const Key('acct_row_password')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('acct_password_current')), 'oldpass1');
    await t.tap(find.byKey(const Key('acct_password_current_ok')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('acct_password_new')), 'newpass1');
    await t.tap(find.byKey(const Key('acct_password_new_ok')));
    await t.pumpAndSettle();
    expect(find.text('Not available on this site.'), findsOneWidget);
  });
}
