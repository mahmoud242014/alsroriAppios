import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_image_mock/network_image_mock.dart';
import 'package:alsrori_app/screens/feed/space_admin_screen.dart';
import 'package:alsrori_app/screens/feed/space_screen.dart';

// Fixture-shaped like the contract sent to the site (GET feed/space/members, POST feed/space/member, POST feed/space/edit).
Map<String, dynamic> ok(dynamic data, {bool more = false}) => {'statusCode': 200, 'body': {'status': 'success', 'data': data, 'has_more': more}};
Map<String, dynamic> u(int i) => {'user_id': i, 'user_name': 'u$i', 'user_fullname': 'Name$i', 'user_picture': ''};

void main() {
  late List<String> calls;
  late List<Map> posts;
  setUp(() {
    calls = [];
    posts = [];
  });

  Future<void> open(WidgetTester t, String type, {String tab = 'Members'}) async {
    await t.pumpWidget(const SizedBox()); // a fresh screen each time
    await t.pump();
    t.view.physicalSize = const Size(900, 2000);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(home: SpaceAdminScreen(type: type, id: '5', title: 'Cairo')));
    await t.pumpAndSettle();
    if (tab != 'Info') {
      await t.tap(find.text(tab));
      await t.pumpAndSettle();
    }
  }

  testWidgets('members page index, has_more, and tabs per space type', (t) async {
    await mockNetworkImagesFor(() async {
      spaceAdminApi = (e, {method = 'GET', body, query}) async {
        calls.add('$method $e ${query?['filter']} ${query?['offset'] ?? '-'}');
        final page = int.tryParse(query?['offset'] ?? '0') ?? 0;
        return ok({'list': [u(page * 10 + 1)]}, more: page < 1);
      };
      await open(t, 'group');
      expect(find.text('Requests'), findsOneWidget);
      expect(calls.first, 'GET feed/space/members members -');
      expect(find.text('Name1'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('sa-more')));
      await t.pumpAndSettle();
      expect(calls.contains('GET feed/space/members members 1'), isTrue);
      expect(find.text('Name11'), findsOneWidget);
      expect(find.byKey(const ValueKey('sa-more')), findsNothing);
      await open(t, 'page');
      expect(find.text('Requests'), findsNothing); // pages have no join requests
      expect(find.byKey(const ValueKey('sa-admin-1')), findsOneWidget); // pages can have admins
      await open(t, 'event');
      expect(find.text('Admins'), findsNothing); // events have no admins list and no member actions
      expect(find.byKey(const ValueKey('sa-remove-1')), findsNothing);
      expect(find.text('Name1'), findsOneWidget);
    });
  });

  testWidgets('approve is direct; remove asks first; 4xx keeps the row with the site message; unknown re-reads and never re-sends', (t) async {
    await mockNetworkImagesFor(() async {
      var mode = 'ok';
      spaceAdminApi = (e, {method = 'GET', body, query}) async {
        if (method == 'POST') {
          posts.add(Map.from(body!));
          if (mode == '400') return {'statusCode': 400, 'body': {'status': 'error', 'message': 'Not allowed'}};
          if (mode == '500') return {'statusCode': 500, 'body': {}};
          return ok({});
        }
        calls.add('GET ${query?['filter']}');
        return ok({'list': [u(1), u(2)]});
      };
      await open(t, 'group', tab: 'Requests');
      await t.tap(find.byKey(const ValueKey('sa-approve-1')));
      await t.pumpAndSettle();
      expect(posts.length, 1);
      expect(RegExp(r'^[A-Za-z0-9_-]{8,64}$').hasMatch(posts[0]['event_id'] as String), isTrue); // write id the site replays
      posts[0].remove('event_id');
      expect(posts, [{'type': 'group', 'id': '5', 'user_id': '1', 'action': 'approve'}]);
      expect(find.text('Name1'), findsNothing);
      await t.tap(find.byKey(const ValueKey('sa-decline-2')));
      await t.pumpAndSettle();
      expect(posts.last['action'], 'decline');

      await open(t, 'group'); // Members
      posts.clear();
      await t.tap(find.byKey(const ValueKey('sa-remove-1')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('sa-confirm')), findsOneWidget);
      expect(posts, isEmpty);
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(posts, isEmpty);

      mode = '400';
      await t.tap(find.byKey(const ValueKey('sa-admin-1')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('sa-confirm-yes')));
      await t.pumpAndSettle();
      expect(posts.single['action'], 'make_admin');
      expect(find.text('Not allowed'), findsOneWidget);
      expect(find.text('Name1'), findsOneWidget);

      mode = '500';
      posts.clear();
      calls.clear();
      await t.tap(find.byKey(const ValueKey('sa-remove-1')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('sa-confirm-yes')));
      await t.pumpAndSettle();
      expect(posts.length, 1); // never re-sent
      expect(calls, ['GET members']); // the list was re-read instead
      expect(find.text('Name1'), findsOneWidget);
    });
  });

  testWidgets('empty and error states; info save sends title and description and shows 4xx text', (t) async {
    await mockNetworkImagesFor(() async {
      var mode = 'empty';
      spaceAdminApi = (e, {method = 'GET', body, query}) async {
        if (method == 'POST') {
          posts.add(Map.from(body!));
          return mode == 'bad' ? {'statusCode': 400, 'body': {'status': 'error', 'message': 'Title too long'}} : ok({});
        }
        return mode == 'err' ? {'statusCode': 500, 'body': {}} : ok({'list': []});
      };
      await open(t, 'event');
      expect(find.byKey(const ValueKey('sa-empty')), findsOneWidget);
      mode = 'err';
      await open(t, 'event');
      expect(find.byKey(const ValueKey('sa-error')), findsOneWidget);
      expect(find.byKey(const ValueKey('sa-retry')), findsOneWidget);
      mode = 'bad';
      await open(t, 'event', tab: 'Info');
      await t.enterText(find.byKey(const ValueKey('sa-title')), 'New name');
      await t.enterText(find.byKey(const ValueKey('sa-desc')), 'About');
      await t.tap(find.byKey(const ValueKey('sa-save')));
      await t.pumpAndSettle();
      final first = posts.single.remove('event_id');
      expect(posts.single, {'type': 'event', 'id': '5', 'title': 'New name', 'description': 'About'});
      expect(find.text('Title too long'), findsOneWidget);
      mode = 'ok';
      posts.clear();
      await t.tap(find.byKey(const ValueKey('sa-save')));
      await t.pumpAndSettle();
      expect(find.text('Saved'), findsOneWidget);
      expect(posts.single['event_id'], first); // a retry after a rejected save reuses its write id
    });
  });

  testWidgets('space screen shows Manage only when feed/space/info says can_manage', (t) async {
    await mockNetworkImagesFor(() async {
      Map<String, dynamic> space() => ok({
            'info': {'id': 5, 'title': 'Cairo group', 'description': '', 'picture': '', 'cover': null, 'count': 12, 'privacy': 'public', 'i_am_in': 'approved'},
            'locked': false,
            'posts': const [],
            'has_more': false,
          });
      addTearDown(() {
        debugSpaceLoader = null;
        debugSpaceInfoLoader = null;
      });
      for (final m in [1, 0, null]) {
        await t.pumpWidget(const SizedBox());
        await t.pump();
        t.view.physicalSize = const Size(900, 1800);
        t.view.devicePixelRatio = 2;
        addTearDown(t.view.reset);
        debugSpaceLoader = (ty, id) async => space();
        debugSpaceInfoLoader = (ty, id) async => ok({'type': 'group', 'id': 5, 'can_post': 0, if (m != null) 'can_manage': m});
        await t.pumpWidget(const ProviderScope(child: MaterialApp(home: SpaceScreen(type: 'group', id: '5'))));
        await t.pumpAndSettle();
        expect(find.byKey(const Key('space_manage')), m == 1 ? findsOneWidget : findsNothing);
      }
    });
  });

  testWidgets('a super admin row has no member actions', (t) async {
    await mockNetworkImagesFor(() async {
      spaceAdminApi = (e, {method = 'GET', body, query}) async => ok([
            {...u(1), 'is_super_admin': true, 'role': 'admin', 'status': 'approved'},
            {...u(2), 'role': 'member', 'status': 'approved'},
          ]);
      await open(t, 'group');
      expect(find.byKey(const ValueKey('sa-remove-1')), findsNothing);
      expect(find.byKey(const ValueKey('sa-remove-2')), findsOneWidget);
    });
  });
}
