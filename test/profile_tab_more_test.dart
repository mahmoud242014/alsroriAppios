import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_image_mock/network_image_mock.dart';
import 'package:alsrori_app/screens/feed/profile_tab_screen.dart';
import 'package:alsrori_app/screens/feed/space_screen.dart';

Map<String, dynamic> ok(List rows, {bool more = false}) => {
      'statusCode': 200,
      'body': {'data': rows, 'has_more': more, 'needs_subscription': false}
    };

Map post(String id, String text) => {
      'post_id': id,
      'post_type': 'article',
      'privacy': 'public',
      'time': DateTime.now().toUtc().subtract(const Duration(hours: 3)).toString().split('.').first,
      'text_plain': text,
      'post_author_name': 'Bob',
      'post_author_picture': 'https://example.com/a.jpg',
      'reactions_total_count': 0,
      'comments': '0',
      'shares': '0',
    };

void main() {
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync().path,
    );
  });

  Future<void> pump(WidgetTester t, String view) async {
    t.view.physicalSize = const Size(640, 1600);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(child: MaterialApp(home: ProfileTabScreen(key: UniqueKey(), username: 'bob', view: view))));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
  }

  testWidgets('the four views are offered and titled', (t) async {
    for (final v in ['blogs', 'products', 'subscribers', 'subscriptions']) {
      expect(profileTabViews.contains(v), true);
    }
  });

  testWidgets('blogs and products ask their view and show post cards', (t) async {
    await mockNetworkImagesFor(() async {
      final asked = <Map<String, String>>[];
      profileTabFetcher = (q) async {
        asked.add(q);
        return ok([post('11', 'first blog'), post('12', 'second blog')]);
      };
      await pump(t, 'blogs');
      expect(asked.first, {'username': 'bob', 'view': 'blogs', 'offset': '0'});
      expect(find.text('first blog'), findsOneWidget);
      expect(find.text('second blog'), findsOneWidget);
      await pump(t, 'products');
      expect(asked.last['view'], 'products');
    });
  });

  testWidgets('subscribers are people rows; subscriptions mix people, pages and groups', (t) async {
    await mockNetworkImagesFor(() async {
      profileTabFetcher = (q) async => ok([
            {'user_id': 8, 'user_name': 's', 'user_firstname': 'Sub', 'user_lastname': 'One', 'user_picture': ''}
          ]);
      await pump(t, 'subscribers');
      expect(find.byKey(const Key('ptab_user_8')), findsOneWidget);
      profileTabFetcher = (q) async => ok([
            {'node_type': 'page', 'page_id': 3, 'page_title': 'My Page', 'page_picture': ''},
            {'node_type': 'group', 'group_id': 6, 'group_title': 'My Group', 'group_picture': ''},
            {'node_type': 'profile', 'user_id': 9, 'user_name': 'p', 'user_firstname': 'Per', 'user_lastname': 'Son', 'user_picture': ''},
          ]);
      await pump(t, 'subscriptions');
      expect(find.byKey(const Key('ptab_subscription_page_3')), findsOneWidget);
      expect(find.byKey(const Key('ptab_subscription_group_6')), findsOneWidget);
      expect(find.byKey(const Key('ptab_user_9')), findsOneWidget);
      expect(find.text('My Page'), findsOneWidget);
      await t.tap(find.byKey(const Key('ptab_subscription_page_3')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      expect(find.byType(SpaceScreen), findsOneWidget);
    });
  });

  testWidgets('a site that turns the feature off shows the nothing-to-show state', (t) async {
    profileTabFetcher = (q) async => {'statusCode': 404, 'body': {}};
    await pump(t, 'subscribers');
    expect(find.byKey(const Key('ptab_off')), findsOneWidget);
  });
}
