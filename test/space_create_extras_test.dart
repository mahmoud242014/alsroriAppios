import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/screens/feed/space_create_screen.dart';

Map<String, dynamic> options({bool pageEvents = false, List<String>? fields, List<Map<String, dynamic>>? custom}) => {
      'statusCode': 200,
      'body': {
        'status': 'success',
        'data': {
          'type': 'page',
          'can_create': 1,
          'categories': [
            {'id': 1, 'name': 'Business'},
          ],
          'privacy_options': ['public'],
          if (pageEvents) 'page_events_enabled': 1,
          if (fields != null) 'fields': fields,
          if (custom != null) 'custom_fields': custom,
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
      return {'statusCode': 200, 'body': {'status': 'success', 'data': {'type': b['type'], 'id': 77}}};
    };
  });

  Future<void> pumpCreate(WidgetTester t, String type, Map<String, dynamic> Function() optionsFor) async {
    t.view.physicalSize = const Size(900, 3200);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    debugSpaceCreateOptions = (ty) async => optionsFor();
    await t.pumpWidget(MaterialApp(home: SpaceCreateScreen(type: type)));
    await t.pumpAndSettle();
  }

  Future<void> vis(WidgetTester t, Finder f) async {
    for (var i = 0; i < 30; i++) {
      if (f.evaluate().isNotEmpty) break;
      await t.drag(find.byType(ListView), const Offset(0, -300));
      await t.pump(const Duration(milliseconds: 100));
    }
    await t.ensureVisible(f);
    await t.pump(const Duration(milliseconds: 100));
  }

  testWidgets('custom fields render by type and are sent as fld_ keys (index / sorted index array / text)', (t) async {
    await pumpCreate(t, 'page', () => options(custom: [
          {'field_id': 9, 'key': 'fld_9', 'label': 'Size', 'type': 'selectbox', 'options': ['S', 'M'], 'mandatory': 1},
          {'field_id': 10, 'key': 'fld_10', 'label': 'Tags', 'type': 'multipleselectbox', 'options': ['a', 'b']},
          {'field_id': 11, 'key': 'fld_11', 'label': 'Note', 'type': 'textbox'},
        ]));
    await t.enterText(find.byKey(const Key('create_title')), 'My Page');
    await t.enterText(find.byKey(const Key('create_username')), 'my.page');
    await t.tap(find.byKey(const Key('create_category')));
    await t.pumpAndSettle();
    await t.tap(find.text('Business').last);
    await t.pumpAndSettle();

    await vis(t, find.byKey(const Key('cf_fld_9')));
    await t.tap(find.byKey(const Key('cf_fld_9')));
    await t.pumpAndSettle();
    await t.tap(find.text('M').last);
    await t.pumpAndSettle();
    await vis(t, find.byKey(const Key('cf_fld_10_1')));
    await t.tap(find.byKey(const Key('cf_fld_10_1')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('cf_fld_10_0')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('cf_fld_11')), 'hello');

    await vis(t, find.byKey(const Key('create_submit')));
    t.widget<FilledButton>(find.byKey(const Key('create_submit'))).onPressed!();
    await t.pumpAndSettle();
    expect(sent, hasLength(1));
    expect(sent[0]['fld_9'], '1'); /* selectbox sends the option index */
    expect(sent[0]['fld_10'], ['0', '1']); /* multipleselectbox sends a sorted index array */
    expect(sent[0]['fld_11'], 'hello');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });

  Future<void> pickDateTime(WidgetTester t, Key key) async {
    await vis(t, find.byKey(key));
    await t.tap(find.byKey(key));
    await t.pumpAndSettle();
    await t.tap(find.text('OK').first); /* date picker */
    await t.pumpAndSettle();
    await t.tap(find.text('OK').first); /* time picker */
    await t.pumpAndSettle();
  }

  testWidgets('event extras reach the body: coordinates, sponsor, page-event ticketing', (t) async {
    await pumpCreate(t, 'event', () => options(
        pageEvents: true,
        fields: ['latitude', 'longitude', 'is_sponsored', 'page_id', 'tickets_link', 'prices']));
    await t.enterText(find.byKey(const Key('create_title')), 'Concert');
    await t.tap(find.byKey(const Key('create_category')));
    await t.pumpAndSettle();
    await t.tap(find.text('Business').last);
    await t.pumpAndSettle();
    await pickDateTime(t, const Key('create_start'));
    await pickDateTime(t, const Key('create_end'));
    await vis(t, find.byKey(const Key('create_lat')));
    await t.enterText(find.byKey(const Key('create_lat')), '30.04');
    await t.enterText(find.byKey(const Key('create_lng')), '31.23');
    await vis(t, find.byKey(const Key('create_sponsored')));
    await t.tap(find.byKey(const Key('create_sponsored')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('create_sponsor_name')), 'Acme');
    await t.enterText(find.byKey(const Key('create_sponsor_url')), 'https://acme.example.com');
    await t.enterText(find.byKey(const Key('create_page_id')), '42');
    await t.enterText(find.byKey(const Key('create_tickets')), 'https://tickets.example.com/concert');
    await t.enterText(find.byKey(const Key('create_prices')), 'VIP 300');
    await vis(t, find.byKey(const Key('create_submit')));
    t.widget<FilledButton>(find.byKey(const Key('create_submit'))).onPressed!();
    await t.pumpAndSettle();
    expect(sent, hasLength(1));
    final b = sent[0];
    expect(b['latitude'], '30.04');
    expect(b['longitude'], '31.23');
    expect(b['is_sponsored'], true);
    expect(b['sponsor_name'], 'Acme');
    expect(b['sponsor_url'], 'https://acme.example.com');
    expect(b['page_id'], '42');
    expect(b['tickets_link'], 'https://tickets.example.com/concert');
    expect(b['prices'], 'VIP 300');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('event extras follow fields[] and page_events_enabled', (t) async {
    /* full extras: fields allow-list names them, page events on */
    await pumpCreate(t, 'event', () => options(
        pageEvents: true,
        fields: ['latitude', 'longitude', 'is_sponsored', 'page_id', 'tickets_link', 'prices']));
    expect(find.byKey(const Key('create_lat')), findsOneWidget);
    expect(find.byKey(const Key('create_lng')), findsOneWidget);
    expect(find.byKey(const Key('create_sponsored')), findsOneWidget);
    expect(find.byKey(const Key('create_page_id')), findsOneWidget);
    expect(find.byKey(const Key('create_tickets')), findsOneWidget);
    expect(find.byKey(const Key('create_prices')), findsOneWidget);
    /* sponsor fields appear only when sponsored */
    expect(find.byKey(const Key('create_sponsor_name')), findsNothing);
    await vis(t, find.byKey(const Key('create_sponsored')));
    await t.tap(find.byKey(const Key('create_sponsored')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('create_sponsor_name')), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));

    /* fields[] limits the extras: sponsor not listed -> hidden */
    await pumpCreate(t, 'event', () => options(pageEvents: true, fields: ['latitude', 'prices']));
    expect(find.byKey(const Key('create_lat')), findsOneWidget);
    expect(find.byKey(const Key('create_sponsored')), findsNothing);
    expect(find.byKey(const Key('create_prices')), findsOneWidget);
    expect(find.byKey(const Key('create_tickets')), findsNothing);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));

    /* page events off: tickets/prices/page_id hidden even though listed */
    await pumpCreate(t, 'event', () => options(fields: ['latitude', 'page_id', 'tickets_link', 'prices']));
    expect(find.byKey(const Key('create_lat')), findsOneWidget);
    expect(find.byKey(const Key('create_page_id')), findsNothing);
    expect(find.byKey(const Key('create_tickets')), findsNothing);
    expect(find.byKey(const Key('create_prices')), findsNothing);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });
}
