import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_image_mock/network_image_mock.dart';
import 'package:alsrori_app/providers/feed_provider.dart';
import 'package:alsrori_app/screens/notifications/notifications_screen.dart';

Map<String, dynamic> n(String action, String name, {String seen = '0'}) => {
      'id': name,
      'action': action,
      'name': name,
      'message': '$name reacted to your post', /* the site's own shape: the name leads the message */
      'url': '',
      'seen': seen,
      'node_type': 'post',
      'time': '2026-12-01 10:00:00',
      'user_picture': '',
    };

List<Map<String, dynamic>> rows() => [
      n('react_love', 'sara'),
      n('comment', 'mahmoud'),
      n('chat_message', 'nada'),
      n('mention', 'omar'),
      n('friend_add', 'heba', seen: '1'),
    ];

void main() {
  group('filterNotifications', () {
    test('all keeps every row and unknown actions only live under all', () {
      final items = [...rows(), n('some_new_action', 'zaki', seen: '1')];
      expect(filterNotifications(items, 'all'), items);
      for (final f in [
        'messages',
        'reactions',
        'comments',
        'mentions',
        'unread'
      ]) {
        final kept = filterNotifications(items, f).cast<Map>();
        expect(kept.any((r) => r['name'] == 'zaki'), isFalse, reason: f);
      }
    });

    test('each kind lands in its own filter', () {
      final items = rows();
      List<String> names(String f) => filterNotifications(items, f)
          .cast<Map>()
          .map((r) => '${r['name']}')
          .toList();
      expect(names('messages'), ['nada']);
      expect(names('reactions'), ['sara']);
      expect(names('comments'), ['mahmoud']);
      expect(names('mentions'), ['omar']);
    });

    test(
        'reactions include story reactions, messages include paid chat and story replies',
        () {
      final items = [
        n('react_story', 'a'),
        n('chat_message_paid', 'b'),
        n('story_reply', 'c')
      ];
      List<String> names(String f) => filterNotifications(items, f)
          .cast<Map>()
          .map((r) => '${r['name']}')
          .toList();
      expect(names('reactions'), ['a']);
      expect(names('messages'), ['b', 'c']);
    });

    test('unread keeps rows the list shows as new (seen != 1)', () {
      final items = rows();
      expect(
          filterNotifications(items, 'unread')
              .cast<Map>()
              .map((r) => '${r['name']}')
              .toList(),
          ['sara', 'mahmoud', 'nada', 'omar']);
    });

    test('non-map entries never crash the filter', () {
      final items = <dynamic>['junk', 42, n('comment', 'mahmoud')];
      expect(filterNotifications(items, 'comments').length, 1);
      expect(filterNotifications(items, 'all').length, 3);
    });
  });

  testWidgets('chips filter the list, and an empty filter says so', (t) async {
    await mockNetworkImagesFor(() async {
      notificationsPageFetcher = (page) async => {
            'statusCode': 200,
            'body': {'data': [], 'has_more': false}
          };
      t.view.physicalSize = const Size(900, 2400);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      notificationsFirstHasMore.value = false;
      await t.pumpWidget(ProviderScope(
        overrides: [notificationsProvider.overrideWith((ref) async => rows())],
        child: const MaterialApp(home: NotificationsRoot()),
      ));
      await t.pumpAndSettle();
      for (final k in notifFilters) {
        expect(find.byKey(ValueKey('notif-filter-$k')), findsOneWidget,
            reason: k);
      }
      expect(find.textContaining('sara'), findsOneWidget);

      await t.tap(find.byKey(const ValueKey('notif-filter-messages')));
      await t.pumpAndSettle();
      expect(find.textContaining('nada'), findsOneWidget);
      expect(find.textContaining('sara'), findsNothing);
      expect(find.textContaining('mahmoud'), findsNothing);

      await t.tap(find.byKey(const ValueKey('notif-filter-reactions')));
      await t.pumpAndSettle();
      expect(find.textContaining('sara'), findsOneWidget);
      expect(find.textContaining('nada'), findsNothing);

      await t.tap(find.byKey(const ValueKey('notif-filter-all')));
      await t.pumpAndSettle();
      expect(find.textContaining('sara'), findsOneWidget);
      expect(find.textContaining('nada'), findsOneWidget);
    });
  });

  testWidgets('a filter with no matching rows shows the empty state',
      (t) async {
    await mockNetworkImagesFor(() async {
      notificationsPageFetcher = (page) async => {
            'statusCode': 200,
            'body': {'data': [], 'has_more': false}
          };
      /* wide enough that every filter chip is on screen, so the tap is real */
      t.view.physicalSize = const Size(1800, 2400);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      notificationsFirstHasMore.value = false;
      await t.pumpWidget(ProviderScope(
        overrides: [
          notificationsProvider
              .overrideWith((ref) async => [n('comment', 'mahmoud')]),
        ],
        child: const MaterialApp(home: NotificationsRoot()),
      ));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('notif-filter-mentions')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('notif-filter-empty')), findsOneWidget);
      expect(find.textContaining('mahmoud'), findsNothing);
      /* the row is back when the filter goes back to All */
      await t.tap(find.byKey(const ValueKey('notif-filter-all')));
      await t.pumpAndSettle();
      expect(find.textContaining('mahmoud'), findsOneWidget);
      expect(find.byKey(const ValueKey('notif-filter-empty')), findsNothing);
    });
  });
}
