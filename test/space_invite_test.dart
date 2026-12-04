import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_image_mock/network_image_mock.dart';

import 'package:alsrori_app/screens/feed/space_admin_screen.dart';

Map<String, dynamic> _ok(Map d) => {
      'statusCode': 200,
      'body': {'status': 'success', 'data': d},
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<Map<String, dynamic>> posted;

  setUp(() {
    posted = [];
    spaceAdminApi = (endpoint, {method = 'GET', body, query}) async {
      if (endpoint == 'feed/friends') {
        return _ok({
          'friends': [
            {'user_id': '11', 'user_fullname': 'Sara Ali', 'user_picture': ''},
            {'user_id': '12', 'user_fullname': 'Omar Zaki', 'user_picture': ''},
          ],
        });
      }
      if (endpoint == 'feed/space/member' && method == 'POST') {
        posted.add(Map<String, dynamic>.from(body ?? const {}));
        return {
          'statusCode': 200,
          'body': {'status': 'success', 'done': true, 'user_id': '11'},
        };
      }
      return _ok({'list': const []});
    };
  });

  tearDown(() {
    spaceAdminApi = (e, {method = 'GET', body, query}) => throw StateError('spaceAdminApi must be stubbed in tests');
  });

  Future<void> open(WidgetTester t, String type) async {
    await mockNetworkImagesFor(() async {
      await t.pumpWidget(MaterialApp(home: SpaceAdminScreen(type: type, id: '9', title: 'Space')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 200));
      await t.tap(find.byKey(const ValueKey('sa-invite')));
      await t.pumpAndSettle();
    });
  }

  testWidgets('a group can invite friends and the invite carries the node and user', (t) async {
    await open(t, 'group');
    expect(find.byKey(const ValueKey('sa-invite-row-11')), findsOneWidget);
    expect(find.byKey(const ValueKey('sa-invite-row-12')), findsOneWidget);

    await t.tap(find.byKey(const ValueKey('sa-invite-send-11')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));

    expect(posted.length, 1);
    expect(posted.first['type'], 'group');
    expect(posted.first['id'], '9');
    expect(posted.first['uid'], '11');
    expect(posted.first['action'], 'invite');
    expect(find.byKey(const ValueKey('sa-invited-11')), findsOneWidget);
  });

  testWidgets('an event invites through the same action', (t) async {
    await open(t, 'event');
    await t.tap(find.byKey(const ValueKey('sa-invite-send-12')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    expect(posted.single['type'], 'event');
    expect(posted.single['uid'], '12');
  });

  testWidgets('pages have no invite entry (the site only invites to groups and events)', (t) async {
    await mockNetworkImagesFor(() async {
      await t.pumpWidget(const MaterialApp(home: SpaceAdminScreen(type: 'page', id: '9')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 200));
      expect(find.byKey(const ValueKey('sa-invite')), findsNothing);
    });
  });

  testWidgets('a refusal shows the site message and keeps the person inviteable', (t) async {
    spaceAdminApi = (endpoint, {method = 'GET', body, query}) async {
      if (endpoint == 'feed/friends') {
        return _ok({
          'friends': [
            {'user_id': '11', 'user_fullname': 'Sara Ali', 'user_picture': ''},
          ],
        });
      }
      return {
        'statusCode': 403,
        'body': {'status': 'error', 'message': 'You can only invite your friends'},
      };
    };
    await open(t, 'group');
    await t.tap(find.byKey(const ValueKey('sa-invite-send-11')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    expect(find.text('You can only invite your friends'), findsOneWidget);
    expect(find.byKey(const ValueKey('sa-invited-11')), findsNothing);
    expect(find.byKey(const ValueKey('sa-invite-send-11')), findsOneWidget);
  });

  testWidgets('the invite carries an idempotency key the site accepts', (t) async {
    await open(t, 'group');
    await t.tap(find.byKey(const ValueKey('sa-invite-send-11')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    final key = '${posted.single['event_id']}';
    expect(RegExp(r'^[A-Za-z0-9_-]{8,64}$').hasMatch(key), isTrue, reason: 'key was $key');
  });

  testWidgets('a retried invite reuses the same idempotency key', (t) async {
    spaceAdminApi = (endpoint, {method = 'GET', body, query}) async {
      if (endpoint == 'feed/friends') {
        return _ok({
          'friends': [
            {'user_id': '11', 'user_fullname': 'Sara Ali', 'user_picture': ''},
          ],
        });
      }
      posted.add(Map<String, dynamic>.from(body ?? const {}));
      return {
        'statusCode': 400,
        'body': {'status': 'error', 'message': 'You can only invite your friends'},
      };
    };
    await open(t, 'group');
    await t.tap(find.byKey(const ValueKey('sa-invite-send-11')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    await t.tap(find.byKey(const ValueKey('sa-invite-send-11')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    expect(posted.length, 2);
    expect(posted[0]['event_id'], posted[1]['event_id']);
  });

  testWidgets('an unconfirmed answer never re-sends and says so', (t) async {
    var n = 0;
    spaceAdminApi = (endpoint, {method = 'GET', body, query}) async {
      if (endpoint == 'feed/friends') {
        return _ok({
          'friends': [
            {'user_id': '11', 'user_fullname': 'Sara Ali', 'user_picture': ''},
          ],
        });
      }
      n++;
      return {'statusCode': 500, 'body': {'status': 'error'}};
    };
    await open(t, 'group');
    await t.tap(find.byKey(const ValueKey('sa-invite-send-11')));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(n, 1, reason: 'no automatic resend');
    expect(find.byKey(const ValueKey('sa-invite-note')), findsOneWidget);
  });
}
