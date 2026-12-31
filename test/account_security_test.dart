import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/screens/settings/account_security_screen.dart';

void main() {
  late List<MapEntry<String, Map<String, dynamic>>> writes;
  Map<String, dynamic> state = {};
  Map<String, dynamic>? detail;

  setUp(() {
    writes = [];
    detail = null;
    state = {
      'account': {'user_name': 'mahmoud', 'user_email': 'm@example.com', 'user_phone': '+201000000000'},
      'security': {'two_factor_enabled': 0},
    };
    accountReader = () async => state;
    /* no real request from a test: the two-factor block comes from the answer set in each test */
    accountDetailReader = () async => detail;
    addTearDown(() => accountDetailReader = () async => null);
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

  /* ---- two-factor, against the block the site documents -------------------------------------
     GET feed/settings/account answers `two_factor`: available, type, enabled, requires, endpoint,
     fields, and for google also gsecret/otpauth_url/qr_url. The row reads that and nothing else. */

  Map<String, dynamic> googleBlock({bool enabled = false, List<String> requires = const []}) => {
        'available': true,
        'type': 'google',
        'enabled': enabled,
        'requires': requires,
        'endpoint': 'POST /feed/settings/account',
        'fields': ['two_factor_enabled', 'gcode'],
        'gsecret': 'LLL2TQABQGDJVVQ3',
        'otpauth_url': 'otpauth://totp/Alsrori:test%40alsrori.local?secret=LLL2TQABQGDJVVQ3',
        'qr_url': '',
      };

  testWidgets('the row is gone when the site says the feature is off there', (t) async {
    detail = {'two_factor': {...googleBlock(), 'available': false}};
    await pump(t);
    expect(find.byKey(const Key('acct_two_factor')), findsNothing);
    /* the older flat fields cannot resurrect it either */
    state['security'] = {'two_factor_available': 0, 'two_factor_enabled': 0};
    await pump(t);
    expect(find.byKey(const Key('acct_two_factor')), findsNothing);
  });

  testWidgets('google: the switch asks for the code and posts it with the flag', (t) async {
    detail = {'two_factor': googleBlock()};
    await pump(t);
    expect(find.byKey(const Key('acct_two_factor')), findsOneWidget);
    await t.tap(find.byKey(const Key('acct_two_factor')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('acct_two_factor_code')), '123456');
    await t.tap(find.byKey(const Key('acct_two_factor_ok')));
    await t.pumpAndSettle();
    expect(writes.single.key, 'feed/settings/account');
    expect(writes.single.value, {'two_factor_enabled': true, 'gcode': '123456'});
  });

  testWidgets('a missing requirement is said in Arabic and nothing is posted', (t) async {
    detail = {'two_factor': googleBlock(requires: ['phone_verified'])};
    await pump(t);
    /* the app's own words for the site's `phone_verified` requirement (the key, since this test
       renders without the translation bundle) */
    expect(find.textContaining('Confirm your phone number'), findsWidgets);
    await t.tap(find.byKey(const Key('acct_two_factor')));
    await t.pumpAndSettle();
    expect(writes, isEmpty, reason: 'the site said what is missing: no request is sent');
  });

  testWidgets('the state is re-read from the site after a change', (t) async {
    detail = {'two_factor': googleBlock()};
    await pump(t);
    var reads = 0;
    accountReader = () async {
      reads++;
      return state;
    };
    await t.tap(find.byKey(const Key('acct_two_factor')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('acct_two_factor_code')), '123456');
    await t.tap(find.byKey(const Key('acct_two_factor_ok')));
    await t.pumpAndSettle();
    expect(reads, greaterThan(0), reason: 'the POST reply carries a stale block, so read again');
  });

  testWidgets('email type posts the flag alone, with no code asked', (t) async {
    detail = {
      'two_factor': {...googleBlock(), 'type': 'email'}
    };
    await pump(t);
    await t.tap(find.byKey(const Key('acct_two_factor')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('acct_two_factor_code')), findsNothing);
    expect(writes.single.value, {'two_factor_enabled': true});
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
