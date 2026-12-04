import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/screens/settings/verification_screen.dart';

// Fixture-shaped like the live contract (GET/POST feed/settings/verification).
Map<String, dynamic> ok(dynamic d) => {'statusCode': 200, 'body': {'status': 'success', 'data': d}};

final requestData = {
  'type': 'user',
  'status': 'request',
  'can_submit': true,
  'docs_required': true,
  'fields': ['message', 'photo', 'passport'],
  'last_request_time': '',
};

void main() {
  Future<void> open(WidgetTester t, {String type = 'user', String? id}) async {
    await t.pumpWidget(const SizedBox());
    await t.pump();
    t.view.physicalSize = const Size(900, 2400);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(home: VerificationScreen(type: type, id: id)));
    await t.pumpAndSettle();
  }

  testWidgets('statuses render: verified, pending with time, declined shows the form when allowed', (t) async {
    verificationApi = (e, {method = 'GET', body, query}) async => ok({...requestData, 'status': 'verified'});
    await open(t);
    expect(find.text('You are verified.'), findsOneWidget);
    expect(find.byKey(const ValueKey('vf-submit')), findsNothing);

    verificationApi = (e, {method = 'GET', body, query}) async => ok({...requestData, 'status': 'pending', 'last_request_time': 'Dec 1'});
    await open(t);
    expect(find.text('Your request is pending review.'), findsOneWidget);
    expect(find.text('Dec 1'), findsOneWidget);
    expect(find.byKey(const ValueKey('vf-submit')), findsNothing);

    verificationApi = (e, {method = 'GET', body, query}) async => ok({...requestData, 'status': 'declined'});
    await open(t);
    expect(find.text('Your request was declined.'), findsOneWidget);
    expect(find.byKey(const ValueKey('vf-submit')), findsOneWidget);
  });

  testWidgets('form posts message and uploaded docs with an event_id; success re-reads as pending', (t) async {
    final posts = <Map>[];
    var status = 'request';
    final queries = <Map>[];
    verificationApi = (e, {method = 'GET', body, query}) async {
      if (method == 'POST') {
        posts.add(Map.from(body!));
        status = 'pending';
        return ok({});
      }
      queries.add(Map.from(query!));
      return ok({...requestData, 'status': status});
    };
    await open(t);
    expect(queries.single, {'type': 'user'});
    await t.enterText(find.byKey(const ValueKey('vf-msg')), 'I run the fan page');
    await t.tap(find.byKey(const ValueKey('vf-photo')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('vf-passport')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('vf-submit')));
    await t.pumpAndSettle();
    expect(posts.length, 1);
    final p = posts.single;
    expect(p['type'], 'user');
    expect(p['message'], 'I run the fan page');
    expect(p['photo'], isNotEmpty);
    expect(p['passport'], isNotEmpty);
    expect(RegExp(r'^[A-Za-z0-9_-]{8,64}$').hasMatch(p['event_id'] as String), isTrue);
    expect(find.text('Your request is pending review.'), findsOneWidget);
  });

  testWidgets('docs_required blocks an empty submit; a retry after rejection reuses the event_id', (t) async {
    final posts = <Map>[];
    verificationApi = (e, {method = 'GET', body, query}) async {
      if (method == 'POST') {
        posts.add(Map.from(body!));
        return posts.length == 1 ? {'statusCode': 400, 'body': {'status': 'error', 'message': 'Documents unclear'}} : ok({});
      }
      return ok(requestData);
    };
    await open(t);
    await t.tap(find.byKey(const ValueKey('vf-submit')));
    await t.pumpAndSettle();
    expect(posts, isEmpty);
    expect(find.text('Documents are required for this request.', findRichText: true), findsWidgets);
    await t.enterText(find.byKey(const ValueKey('vf-msg')), 'note');
    await t.tap(find.byKey(const ValueKey('vf-photo')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('vf-submit')));
    await t.pumpAndSettle();
    expect(find.text('Documents unclear'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('vf-submit')));
    await t.pumpAndSettle();
    expect(posts.length, 2);
    expect(posts[0]['event_id'], posts[1]['event_id']);
  });

  testWidgets('page requests send business fields and the page id; 404 shows not available', (t) async {
    final posts = <Map>[];
    final queries = <Map>[];
    verificationApi = (e, {method = 'GET', body, query}) async {
      if (method == 'POST') {
        posts.add(Map.from(body!));
        return ok({});
      }
      queries.add(Map.from(query!));
      return ok({...requestData, 'type': 'page'});
    };
    await open(t, type: 'page', id: '9');
    expect(queries.single, {'type': 'page', 'id': '9'});
    expect(find.byKey(const ValueKey('vf-website')), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('vf-msg')), 'm');
    await t.enterText(find.byKey(const ValueKey('vf-website')), 'https://shop.example');
    await t.enterText(find.byKey(const ValueKey('vf-address')), 'Cairo');
    await t.tap(find.byKey(const ValueKey('vf-photo')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('vf-submit')));
    await t.pumpAndSettle();
    expect(posts.single['id'], '9');
    expect(posts.single['business_website'], 'https://shop.example');
    expect(posts.single['business_address'], 'Cairo');

    verificationApi = (e, {method = 'GET', body, query}) async => {'statusCode': 404, 'body': {}};
    await open(t);
    expect(find.byKey(const ValueKey('vf-error')), findsOneWidget);
  });
}
