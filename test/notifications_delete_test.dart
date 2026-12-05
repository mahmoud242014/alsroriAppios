import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_image_mock/network_image_mock.dart';
import 'package:alsrori_app/providers/feed_provider.dart';
import 'package:alsrori_app/screens/notifications/notifications_screen.dart';

Map<String, dynamic> n(String name) => {
      'id': name,
      'action': 'comment',
      'name': name,
      'message': 'msg $name',
      'url': '',
      'seen': '0',
      'node_type': 'post',
      'time': '2026-12-01 10:00:00',
      'user_picture': '',
    };

void main() {
  late int rows;
  setUp(() {
    rows = 2;
    notificationsPageFetcher = (page) async => {
          'statusCode': 200,
          'body': {'data': [], 'has_more': false}
        };
    notificationsFirstHasMore.value = false;
  });
  tearDown(() => debugDeleteAllNotifications = null);

  Future<void> pump(WidgetTester t) async {
    t.view.physicalSize = const Size(1200, 2400);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
      overrides: [
        notificationsProvider.overrideWith((ref) async => [
              for (var i = 0; i < rows; i++) n('user$i'),
            ]),
      ],
      child: const MaterialApp(home: NotificationsRoot()),
    ));
    await t.pumpAndSettle();
  }

  testWidgets('Delete All asks first and cancel deletes nothing', (t) async {
    await mockNetworkImagesFor(() async {
      var calls = 0;
      debugDeleteAllNotifications = () async {
        calls++;
        return {
          'statusCode': 200,
          'body': {
            'data': {'deleted': true}
          }
        };
      };
      await pump(t);
      await t.tap(find.byKey(const ValueKey('notif_delete_all')));
      await t.pumpAndSettle();
      expect(find.text('Delete all notifications?'), findsOneWidget);
      expect(find.text('This cannot be undone.'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('notif-delete-cancel')));
      await t.pumpAndSettle();
      expect(calls, 0);
      expect(find.textContaining('user0'), findsOneWidget);
    });
  });

  testWidgets('confirming deletes, empties the list and says so', (t) async {
    await mockNetworkImagesFor(() async {
      var calls = 0;
      debugDeleteAllNotifications = () async {
        calls++;
        rows = 0;
        return {
          'statusCode': 200,
          'body': {
            'data': {'deleted': true}
          }
        };
      };
      await pump(t);
      await t.tap(find.byKey(const ValueKey('notif_delete_all')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('notif-delete-confirm')));
      await t.pumpAndSettle();
      expect(calls, 1);
      expect(find.textContaining('user0'), findsNothing);
      expect(find.text('All notifications deleted'), findsOneWidget);
    });
  });

  testWidgets('a refused delete keeps the rows and says it could not delete',
      (t) async {
    await mockNetworkImagesFor(() async {
      debugDeleteAllNotifications = () async => {'statusCode': 500, 'body': {}};
      await pump(t);
      await t.tap(find.byKey(const ValueKey('notif_delete_all')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('notif-delete-confirm')));
      await t.pumpAndSettle();
      expect(find.textContaining('user0'), findsOneWidget);
      expect(find.text('Could not delete the notifications'), findsOneWidget);
    });
  });

  testWidgets('a thrown delete is reported, never read as done', (t) async {
    await mockNetworkImagesFor(() async {
      debugDeleteAllNotifications = () async => throw 'offline';
      await pump(t);
      await t.tap(find.byKey(const ValueKey('notif_delete_all')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('notif-delete-confirm')));
      await t.pumpAndSettle();
      expect(find.textContaining('user0'), findsOneWidget);
      expect(find.text('Could not delete the notifications'), findsOneWidget);
    });
  });
}
