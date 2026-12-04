import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/screens/settings/sessions_screen.dart';

// Fixture-shaped like the proposed contract (GET feed/settings/sessions, POST feed/settings/session/revoke).
Map<String, dynamic> ok(dynamic d) => {'statusCode': 200, 'body': {'status': 'success', 'data': d}};

void main() {
  Future<void> open(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump();
    t.view.physicalSize = const Size(900, 1800);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(const MaterialApp(home: SessionsScreen()));
    await t.pumpAndSettle();
  }

  final rows = [
    {'session_id': 'a', 'device': 'Chrome on Windows', 'ip_masked': '41.2.x.x', 'last_active': 'now', 'current': true},
    {'session_id': 'b', 'device': 'iPhone', 'ip_masked': '156.1.x.x', 'last_active': 'yesterday', 'current': false},
  ];

  testWidgets('current session has no sign-out; other asks first; 200 removes it', (t) async {
    final posts = <Map>[];
    sessionsApi = (e, {method = 'GET', body}) async {
      if (method == 'POST') {
        posts.add(Map.from(body!));
        return ok({});
      }
      return ok(rows);
    };
    await open(t);
    expect(find.byKey(const ValueKey('ss-out-a')), findsNothing);
    expect(find.textContaining('This device'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('ss-out-b')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('ss-confirm')), findsOneWidget);
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(posts, isEmpty);
    await t.tap(find.byKey(const ValueKey('ss-out-b')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('ss-confirm-yes')));
    await t.pumpAndSettle();
    expect(posts.length, 1);
    expect(posts.single['session_id'], 'b');
    expect(posts.single['event_id'], isA<String>());
    expect(RegExp(r'^[A-Za-z0-9_-]{8,64}$').hasMatch(posts.single['event_id'] as String), isTrue);
    expect(find.byKey(const ValueKey('ss-row-b')), findsNothing);
  });

  testWidgets('current_known:false hides sign-out buttons', (t) async {
    sessionsApi = (e, {method = 'GET', body}) async => {'statusCode': 200, 'body': {'status': 'success', 'data': rows, 'current_known': false}};
    await open(t);
    expect(find.byKey(const ValueKey('ss-out-b')), findsNothing);
    expect(find.byKey(const ValueKey('ss-row-b')), findsOneWidget);
  });

  testWidgets('a retry after a rejected revoke reuses the same event_id', (t) async {
    final posts = <Map>[];
    sessionsApi = (e, {method = 'GET', body}) async {
      if (method == 'POST') {
        posts.add(Map.from(body!));
        return posts.length == 1 ? {'statusCode': 400, 'body': {'status': 'error', 'message': 'Session not found'}} : ok({});
      }
      return ok(rows);
    };
    await open(t);
    for (var i = 0; i < 2; i++) {
      await t.tap(find.byKey(const ValueKey('ss-out-b')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('ss-confirm-yes')));
      await t.pumpAndSettle();
    }
    expect(posts.length, 2);
    expect(posts[0]['event_id'], posts[1]['event_id']);
    expect(find.byKey(const ValueKey('ss-row-b')), findsNothing);
  });

  testWidgets('4xx shows the site text and keeps the row; unknown re-reads, never re-sends; 404 and errors have states', (t) async {
    var mode = '400';
    var gets = 0;
    var posts = 0;
    sessionsApi = (e, {method = 'GET', body}) async {
      if (method == 'POST') {
        posts++;
        return mode == '400' ? {'statusCode': 400, 'body': {'status': 'error', 'message': 'Session not found'}} : {'statusCode': 500, 'body': {}};
      }
      gets++;
      return ok(rows);
    };
    await open(t);
    await t.tap(find.byKey(const ValueKey('ss-out-b')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('ss-confirm-yes')));
    await t.pumpAndSettle();
    expect(find.text('Session not found'), findsOneWidget);
    expect(find.byKey(const ValueKey('ss-row-b')), findsOneWidget);
    mode = '500';
    gets = 0;
    await t.tap(find.byKey(const ValueKey('ss-out-b')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('ss-confirm-yes')));
    await t.pumpAndSettle();
    expect(posts, 2);
    expect(gets, 1);
    sessionsApi = (e, {method = 'GET', body}) async => {'statusCode': 404, 'body': {}};
    await open(t);
    expect(find.byKey(const ValueKey('ss-error')), findsOneWidget);
    sessionsApi = (e, {method = 'GET', body}) async => ok([]);
    await open(t);
    expect(find.byKey(const ValueKey('ss-empty')), findsOneWidget);
  });
}
