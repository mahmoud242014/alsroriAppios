import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_image_mock/network_image_mock.dart';
import 'package:alsrori_app/screens/feed/friends_screen.dart';

Map<String, dynamic> u(int i) => {'user_id': '$i', 'user_name': 'u$i', 'user_fullname': 'Name$i', 'user_picture': ''};

void main() {
  testWidgets('friends: page index, has_more false hides the button, first page has_more false hides it at once', (t) async {
    await mockNetworkImagesFor(() async {
      final asked = <String>[];
      friendsFetcher = (e, q) async {
        asked.add('$e ${q['offset'] ?? '-'}');
        final page = int.tryParse(q['offset'] ?? '0') ?? 0;
        return {'statusCode': 200, 'body': {'data': [u(page * 10 + 1)], 'has_more': page < 1}};
      };
      t.view.physicalSize = const Size(900, 2000);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      await t.pumpWidget(const ProviderScope(child: MaterialApp(home: FriendsScreen(userId: '7'))));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('friends_more')), findsOneWidget);
      await t.tap(find.byKey(const Key('friends_more')));
      await t.pumpAndSettle();
      expect(asked, ['feed/friends -', 'feed/friends 1']);
      expect(find.text('Name11'), findsOneWidget);
      expect(find.byKey(const Key('friends_more')), findsNothing);
      /* first page says no more: no button, no extra request */
      asked.clear();
      friendsFetcher = (e, q) async {
        asked.add(e);
        return {'statusCode': 200, 'body': {'data': [u(5)], 'has_more': false}};
      };
      await t.pumpWidget(const ProviderScope(child: MaterialApp(home: FriendsScreen(userId: '8'))));
      await t.pumpAndSettle();
      expect(find.text('Name5'), findsOneWidget);
      expect(find.byKey(const Key('friends_more')), findsNothing);
      expect(asked, ['feed/friends']);
    });
  });

  testWidgets('requests: same rules on feed/friend_requests', (t) async {
    await mockNetworkImagesFor(() async {
      final asked = <String>[];
      friendsFetcher = (e, q) async {
        asked.add('$e ${q['offset'] ?? '-'}');
        if (e == 'feed/friends') return {'statusCode': 200, 'body': {'data': [u(1)], 'has_more': false}};
        final page = int.tryParse(q['offset'] ?? '0') ?? 0;
        return {'statusCode': 200, 'body': {'data': [u(100 + page)], 'has_more': page < 1}};
      };
      t.view.physicalSize = const Size(900, 2000);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      await t.pumpWidget(const ProviderScope(child: MaterialApp(home: FriendsScreen())));
      await t.pumpAndSettle();
      await t.tap(find.text('Requests'));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('requests_more')), findsOneWidget);
      await t.tap(find.byKey(const Key('requests_more')));
      await t.pumpAndSettle();
      expect(asked.contains('feed/friend_requests 1'), isTrue);
      expect(find.byKey(const Key('requests_more')), findsNothing);
    });
  });
}
