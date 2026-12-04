import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/screens/settings/invitations_screen.dart';

// Fixture-shaped like the live contract (GET feed/invitations; POST generate/email).
Map<String, dynamic> ok(dynamic d) => {'statusCode': 200, 'body': {'status': 'success', 'data': d}};

final data = {
  'codes': [
    {'code': 'ABC123', 'link': 'https://alsrori.com/?inv=ABC123', 'used': false, 'created_date': 'Dec 1', 'used_date': '', 'used_by': ''},
    {'code': 'OLD999', 'link': 'https://alsrori.com/?inv=OLD999', 'used': true, 'created_date': 'Nov 1', 'used_date': 'Nov 3', 'used_by': 'Sara'},
  ],
  'stats': {'available': 3, 'generated': 5, 'used': 2},
  'limit': 10,
  'can_generate': true,
};

void main() {
  Future<void> open(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump();
    t.view.physicalSize = const Size(900, 2600);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(const MaterialApp(home: InvitationsScreen()));
    await t.pumpAndSettle();
  }

  testWidgets('lists codes and stats; used rows have no copy action; generate posts event_id and re-reads', (t) async {
    final posts = <Map>[];
    var gets = 0;
    invitationsApi = (e, {method = 'GET', body}) async {
      if (method == 'POST') {
        posts.add({'endpoint': e, ...Map.from(body!)});
        return ok({'code': 'NEW777', 'link': 'https://alsrori.com/?inv=NEW777'});
      }
      gets++;
      return ok(data);
    };
    await open(t);
    expect(find.byKey(const ValueKey('inv-code-ABC123')), findsOneWidget);
    expect(find.byKey(const ValueKey('inv-code-OLD999')), findsOneWidget);
    expect(find.byKey(const ValueKey('inv-copy-OLD999')), findsNothing);
    expect(find.byKey(const ValueKey('inv-copy-ABC123')), findsOneWidget);
    expect(find.byKey(const ValueKey('inv-stats')), findsOneWidget);
    gets = 0;
    await t.tap(find.byKey(const ValueKey('inv-gen')));
    await t.pumpAndSettle();
    expect(posts.single['endpoint'], 'feed/invitations/generate');
    expect(RegExp(r'^[A-Za-z0-9_-]{8,64}$').hasMatch(posts.single['event_id'] as String), isTrue);
    expect(gets, 1);
    expect(find.text('Code created.'), findsOneWidget);
  });

  testWidgets('email send needs an address, sends optional code, and a retry reuses the event_id', (t) async {
    final posts = <Map>[];
    invitationsApi = (e, {method = 'GET', body}) async {
      if (method == 'POST') {
        posts.add({'endpoint': e, ...Map.from(body!)});
        return posts.length == 1 ? {'statusCode': 500, 'body': {}} : ok({});
      }
      return ok(data);
    };
    await open(t);
    await t.tap(find.byKey(const ValueKey('inv-send')));
    await t.pumpAndSettle();
    expect(posts, isEmpty);
    expect(find.text('Enter an email first.'), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('inv-email')), 'sara@example.com');
    await t.tap(find.byKey(const ValueKey('inv-send')));
    await t.pumpAndSettle();
    expect(posts.single['endpoint'], 'feed/invitations/email');
    expect(posts.single['email'], 'sara@example.com');
    expect(find.text('Could not confirm. The list was re-read.'), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('inv-email')), 'sara@example.com');
    await t.tap(find.byKey(const ValueKey('inv-send')));
    await t.pumpAndSettle();
    expect(posts.length, 2);
    expect(posts[0]['event_id'], posts[1]['event_id']);
    expect(find.text('Invitation sent.'), findsOneWidget);
  });

  testWidgets('404 shows not available; generate hidden when can_generate is false', (t) async {
    invitationsApi = (e, {method = 'GET', body}) async => {'statusCode': 404, 'body': {'status': 'error', 'message': 'invitation system disabled'}};
    await open(t);
    expect(find.byKey(const ValueKey('inv-error')), findsOneWidget);
    invitationsApi = (e, {method = 'GET', body}) async => ok({...data, 'can_generate': false});
    await open(t);
    expect(find.byKey(const ValueKey('inv-gen')), findsNothing);
    expect(find.byKey(const ValueKey('inv-code-ABC123')), findsOneWidget);
  });
}
