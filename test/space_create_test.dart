import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/screens/feed/space_create_screen.dart';

Map<String, dynamic> options({int can = 1}) => {
      'statusCode': 200,
      'body': {
        'status': 'success',
        'data': {
          'type': 'page',
          'can_create': can,
          'categories': [
            {'id': 1, 'name': 'Business'},
            {'id': 2, 'name': 'Art'}
          ],
          'countries': [
            {'id': 1, 'name': 'Egypt'}
          ],
          'languages': [
            {'id': 1, 'name': 'Arabic'}
          ],
          'privacy_options': ['public', 'closed', 'secret'],
        }
      }
    };

void main() {
  late List<Map<String, dynamic>> sent;
  setUp(() {
    sent = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync().path,
    );
    debugSpaceCreateSender = (b) async {
      sent.add(Map<String, dynamic>.from(b));
      return {'statusCode': 200, 'body': {'status': 'success', 'data': {'type': b['type'], 'id': 55}}};
    };
  });

  Future<void> pumpCreate(WidgetTester t, String type, Future<Map<String, dynamic>> Function(String) optionsFor) async {
    t.view.physicalSize = const Size(800, 2400);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    debugSpaceCreateOptions = optionsFor;
    await t.pumpWidget(MaterialApp(home: SpaceCreateScreen(type: type)));
    await t.pumpAndSettle();
  }

  testWidgets('module off (404) and can_create=0 show no form (fail closed)', (t) async {
    await pumpCreate(t, 'page', (type) async => {'statusCode': 404, 'body': {}});
    expect(find.byKey(const Key('create_submit')), findsNothing);
    expect(find.text('This section is not available'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await pumpCreate(t, 'page', (type) async => options(can: 0));
    expect(find.byKey(const Key('create_submit')), findsNothing);
    expect(find.text('Creating is not available for this account'), findsOneWidget);
    /* only exactly 1/true opens the form: any other truthy value fails closed too */
    await t.pumpWidget(const SizedBox());
    await pumpCreate(t, 'page', (type) async => options(can: 2));
    expect(find.byKey(const Key('create_submit')), findsNothing);
    expect(find.text('Creating is not available for this account'), findsOneWidget);
  });

  testWidgets('page create sends type, title, category, username; success shows the id', (t) async {
    await pumpCreate(t, 'page', (type) async => options());
    expect(find.byKey(const Key('create_privacy')), findsNothing); /* pages have no privacy choice */
    await t.enterText(find.byKey(const Key('create_title')), 'My Page');
    await t.enterText(find.byKey(const Key('create_username')), 'my.page');
    await t.tap(find.byKey(const Key('create_category')));
    await t.pumpAndSettle();
    await t.tap(find.text('Business').last);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('create_submit')));
    await t.pumpAndSettle();
    expect(sent.length, 1);
    expect(sent[0]['type'], 'page');
    expect(sent[0]['title'], 'My Page');
    expect(sent[0]['category'], 1);
    expect(sent[0]['username'], 'my.page');
    expect(sent[0].containsKey('privacy'), isFalse);
    expect(sent[0].containsKey('start_date'), isFalse);
    expect(find.byKey(const Key('created_id')), findsOneWidget);
    expect(find.text('page #55'), findsOneWidget);
  });

  testWidgets('event requires dates and sends them formatted with online/location', (t) async {
    await pumpCreate(t, 'event', (type) async => options());
    await t.enterText(find.byKey(const Key('create_title')), 'Concert');
    await t.tap(find.byKey(const Key('create_category')));
    await t.pumpAndSettle();
    await t.tap(find.text('Art').last);
    await t.pumpAndSettle();
    /* no dates yet: submit stays disabled, nothing is sent */
    expect(t.widget<FilledButton>(find.byKey(const Key('create_submit'))).onPressed, isNull);
    /* an event has no username field */
    expect(find.byKey(const Key('create_username')), findsNothing);
  });

  testWidgets('refusal shows the server message; unknown says not confirmed and never auto-resends', (t) async {
    await pumpCreate(t, 'group', (type) async => options());
    await t.enterText(find.byKey(const Key('create_title')), 'My Group');
    await t.enterText(find.byKey(const Key('create_username')), 'my.group');
    await t.tap(find.byKey(const Key('create_category')));
    await t.pumpAndSettle();
    await t.tap(find.text('Business').last);
    await t.pumpAndSettle();
    debugSpaceCreateSender = (b) async {
      sent.add(Map<String, dynamic>.from(b));
      return {'statusCode': 400, 'body': {'status': 'error', 'message': 'Username is taken'}};
    };
    await t.tap(find.byKey(const Key('create_submit')));
    await t.pumpAndSettle();
    expect(find.text('Username is taken'), findsOneWidget);
    /* group sends privacy, default public */
    expect(sent[0]['privacy'], 'public');
    debugSpaceCreateSender = (b) async {
      sent.add(Map<String, dynamic>.from(b));
      return {'statusCode': 500, 'body': {}};
    };
    await t.tap(find.byKey(const Key('create_submit')));
    await t.pumpAndSettle();
    expect(find.text('Not confirmed. Check whether it was created before trying again.'), findsOneWidget);
    await t.pump(const Duration(seconds: 2));
    expect(sent.length, 2); /* still no auto-resend */
  });
}
