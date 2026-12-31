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

  testWidgets('a username change posts the site\'s own field names', (t) async {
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
    /* the live route answers 400 «لا يوجد ما يتم تحديثه» to `user_name` and `current_password`:
       the names it reads are `username` and `password` */
    expect(writes.first.value, {'username': 'mahmoud2', 'password': 'secret123'});
  });

  testWidgets('a password change goes to the password route the site documents', (t) async {
    await pump(t);
    await t.tap(find.byKey(const Key('acct_row_password')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('acct_password_current')), 'oldpass1');
    await t.tap(find.byKey(const Key('acct_password_current_ok')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('acct_password_new')), 'newpass1');
    await t.tap(find.byKey(const Key('acct_password_new_ok')));
    await t.pumpAndSettle();
    expect(writes.length, 1);
    expect(writes.first.key, 'feed/settings/password');
    expect(writes.first.value, {'current': 'oldpass1', 'new': 'newpass1', 'confirm': 'newpass1'});
  });

  testWidgets('the two-factor row reports the state and sends nothing', (t) async {
    await pump(t);
    await t.tap(find.byKey(const Key('acct_two_factor')));
    await t.pumpAndSettle();
    /* feed/settings/account has no two-factor write at all: every shape of it answers 400 */
    expect(writes, isEmpty);
    /* the row says on or off, and never sends the person to the site */
    expect(find.text('Managed on the site'), findsNothing);
    expect(find.textContaining('Off'), findsWidgets);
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
    /* this test draws without the bundle, so tr() answers the key itself */
    expect(find.text('This service is not available right now.'), findsOneWidget);
  });
}
