import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/feed/group_pending_screen.dart';
import 'package:alsrori_app/screens/feed/space_screen.dart';

/// The admin's queue: read with pending=1, drawn as the posts waiting, and absent for anyone the
/// wall does not call the admin.
Map<String, dynamic> wrap(Object? data) => {
      'statusCode': 200,
      'body': {'status': 'success', 'data': data}
    };

void main() {
  tearDown(() {
    debugGroupReader = null;
    debugGroupApprove = null;
    debugGroupDecline = null;
  });

  testWidgets('a group id that is not a positive integer sends nothing', (t) async {
    /* feed/posts answers 400 for group_id=0, so the screen does not ask: an id like that is not a
       group, and a 400 in the site's log is not a defect worth keeping */
    final asked = <String>[];
    debugGroupReader = (path, query) async {
      asked.add(path);
      return wrap({'posts': <dynamic>[]});
    };
    for (final id in <String>['0', '', 'abc']) {
      await t.pumpWidget(MaterialApp(home: GroupPendingScreen(groupId: id)));
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
    }
    expect(asked, isEmpty);
  });

  testWidgets('the queue asks pending=1 and lists what is waiting', (t) async {
    final asked = <String>[];
    debugGroupReader = (path, query) async {
      asked.add('$path:${query['pending'] ?? '-'}');
      return wrap({
        'posts': [
          {'post_id': '91', 'text_plain': 'منشور في انتظار الموافقة', 'post_author_name': 'سارة'},
        ],
        'is_admin': true,
        'pending': 1,
      });
    };
    await t.pumpWidget(const MaterialApp(home: GroupPendingScreen(groupId: '5')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));

    expect(asked, contains('feed/posts:1'));
    expect(find.byKey(const ValueKey('group_pending_list')), findsOneWidget);
    expect(find.textContaining('منشور في انتظار الموافقة'), findsOneWidget);
  });

  testWidgets('approving a row calls the site and takes it out of the queue', (t) async {
    final approved = <String>[];
    debugGroupApprove = (postId) async {
      approved.add(postId);
      return {
        'statusCode': 200,
        'body': {
          'status': 'success',
          'data': {'post_id': postId, 'group_id': '5', 'approved': true}
        }
      };
    };
    debugGroupReader = (path, query) async => wrap({
          'posts': [
            {'post_id': '91', 'text_plain': 'منشور في انتظار الموافقة', 'post_author_name': 'سارة'},
          ],
          'is_admin': true,
          'pending': 1,
        });
    await t.pumpWidget(const MaterialApp(home: GroupPendingScreen(groupId: '5')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));

    expect(find.byKey(const ValueKey('group_approve_91')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('group_approve_91')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));

    expect(approved, ['91']);
    expect(find.byKey(const ValueKey('group_pending_91')), findsNothing);
  });

  testWidgets('an empty queue says so', (t) async {
    debugGroupReader = (path, query) async => wrap({'posts': [], 'is_admin': true, 'pending': 0});
    await t.pumpWidget(const MaterialApp(home: GroupPendingScreen(groupId: '5')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const ValueKey('group_pending_empty')), findsOneWidget);
  });

  testWidgets('the group page carries the queue control for its admin only', (t) async {
    debugGroupReader = (path, query) async {
      if (path == 'groups/get') {
        return wrap({
          'group': {
            'group_id': '5',
            'group_title': 'مجموعة السروي',
            'group_members': 12,
            'group_privacy': 'open',
            'i_joined': true,
            'i_admin': true,
          },
        });
      }
      return wrap({'posts': [], 'is_admin': true, 'pending': 2});
    };
    await t.pumpWidget(const ProviderScope(
      child: MaterialApp(home: SpaceScreen(type: 'group', id: '5')),
    ));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const Key('space_pending_queue')), findsOneWidget);
  });

  testWidgets('decline deletes through the site\'s own route and drops the row', (t) async {
    final declined = <String>[];
    debugGroupReader = (path, query) async => wrap({
          'posts': [
            {'post_id': '92', 'text_plain': 'منشور آخر قيد الانتظار', 'post_author_name': 'سارة'},
          ],
          'is_admin': true,
          'pending': 1,
        });
    debugGroupDecline = (postId) async {
      declined.add(postId);
      return wrap({'post_id': postId, 'group_id': 15, 'declined': true, 'word': 'رفض'});
    };
    await t.pumpWidget(const MaterialApp(home: GroupPendingScreen(groupId: '5')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const ValueKey('group_decline_92')), findsOneWidget);
    /* no localization delegate in this harness, so the key is what the control draws */
    expect(find.text('Decline'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('group_decline_92')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(declined, ['92']);
    expect(find.byKey(const ValueKey('group_decline_92')), findsNothing);
  });
}
