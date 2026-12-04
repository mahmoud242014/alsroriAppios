import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_image_mock/network_image_mock.dart';
import 'package:alsrori_app/providers/feed_provider.dart';
import 'package:alsrori_app/screens/notifications/notifications_screen.dart';

Map<String, dynamic> n(int i) => {'id': '$i', 'action': 'post_comment', 'name': 'user$i', 'message': 'msg$i', 'url': '', 'seen': '0', 'node_type': 'post', 'time': '2026-12-01 10:00:00', 'user_picture': ''};

void main() {
  testWidgets('notifications: first has_more shows Load more; page index 1 then 2; failure keeps list with Retry; last page hides it', (t) async {
    await mockNetworkImagesFor(() async {
      final asked = <int>[];
      var fail = true;
      notificationsPageFetcher = (page) async {
        asked.add(page);
        if (page == 1 && fail) return {'statusCode': 500, 'body': {}};
        return {'statusCode': 200, 'body': {'data': [n(page * 10)], 'has_more': page < 2}};
      };
      t.view.physicalSize = const Size(900, 2400);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      notificationsFirstHasMore.value = true;
      await t.pumpWidget(ProviderScope(
        overrides: [notificationsProvider.overrideWith((ref) async => [n(1)])],
        child: const MaterialApp(home: NotificationsRoot()),
      ));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('notif_more')), findsOneWidget);
      await t.tap(find.byKey(const Key('notif_more')));
      await t.pumpAndSettle();
      expect(asked, [1]);
      expect(find.byKey(const Key('notif_more')), findsOneWidget); /* Retry */
      expect(find.textContaining('user1'), findsWidgets);
      fail = false;
      await t.tap(find.byKey(const Key('notif_more')));
      await t.pumpAndSettle();
      expect(asked, [1, 1]);
      expect(find.textContaining('user10'), findsWidgets);
      await t.tap(find.byKey(const Key('notif_more')));
      await t.pumpAndSettle();
      expect(asked, [1, 1, 2]);
      expect(find.textContaining('user20'), findsWidgets);
      expect(find.byKey(const Key('notif_more')), findsNothing); /* has_more false */
    });
  });

  testWidgets('notifications: no has_more on the first page means no button', (t) async {
    await mockNetworkImagesFor(() async {
      t.view.physicalSize = const Size(900, 2400);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      notificationsFirstHasMore.value = false;
      await t.pumpWidget(ProviderScope(
        overrides: [notificationsProvider.overrideWith((ref) async => [n(1)])],
        child: const MaterialApp(home: NotificationsRoot()),
      ));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('notif_more')), findsNothing);
    });
  });
}
