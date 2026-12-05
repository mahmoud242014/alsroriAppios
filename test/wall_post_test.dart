import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_image_mock/network_image_mock.dart';
import 'package:alsrori_app/screens/feed/money_gifts.dart';
import 'package:alsrori_app/screens/feed/post_composer_screen.dart';
import 'package:alsrori_app/screens/feed/profile_screen.dart';
import 'package:alsrori_app/providers/feed_provider.dart';
import 'support/highlights_stub.dart';

Map<String, dynamic> ok(Map data) => {'statusCode': 200, 'body': {'data': data}};

void main() {
  setUp(() => stubHighlights());
  test('flags parse: closed unless both switches are on; unreadable is closed', () {
    expect(MoneyStatus.fromBody(ok({'posts_ext_enabled': 1, 'wall_posts_enabled': 1})).wallPosts, isTrue);
    expect(MoneyStatus.fromBody(ok({'posts_ext_enabled': 1, 'wall_posts_enabled': 0})).wallPosts, isFalse);
    expect(MoneyStatus.fromBody(ok({'wall_posts_enabled': 1})).wallPosts, isFalse);
    expect(MoneyStatus.fromBody({'statusCode': 500, 'body': {}}).wallPosts, isFalse);
    final m = MoneyStatus.fromBody(ok({'support_center_enabled': 1, 'support_app_enabled': 1, 'colored_posts_enabled': 1, 'posts_ext_enabled': 1}));
    expect(m.supportCenter, isTrue);
    expect(m.coloredPosts, isTrue);
    expect(m.tips, isFalse); /* tips flag absent: stays off */
  });

  testWidgets('wall post: space_type user + target id, public, 400 shown and nothing sent twice', (t) async {
    await mockNetworkImagesFor(() async {
      final sent = <Map<String, dynamic>>[];
      var fail = true;
      composerApi = (endpoint, {method, body}) async {
        switch (endpoint) {
          case 'feed/modules':
            return ok({'audience_choice': 1});
          case 'feed/composer/options':
            return ok({'feelings': [], 'feeling_values': [], 'can_add_location': false});
          case 'feed/post/publish':
            sent.add(Map<String, dynamic>.from(body!));
            if (fail) {
              fail = false;
              return {'statusCode': 403, 'body': {'message': 'Wall posts are disabled'}};
            }
            return ok({'post_id': 5});
        }
        return {'statusCode': 404, 'body': {}};
      };
      t.view.physicalSize = const Size(800, 1800);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      await t.pumpWidget(const ProviderScope(child: MaterialApp(home: PostComposerScreen(spaceType: 'user', spaceId: '9', spaceTitle: 'Sam'))));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('audience-menu')), findsNothing);
      await t.enterText(find.byType(TextField).first, 'hi sam');
      await t.pumpAndSettle();
      await t.tap(find.text('Post'));
      await t.pumpAndSettle();
      expect(sent.length, 1);
      expect(sent[0]['space_type'], 'user');
      expect(sent[0]['space_id'], '9');
      expect(sent[0]['privacy'], 'public');
      expect(find.text('Wall posts are disabled'), findsOneWidget);
    });
  });

  testWidgets('profile: write-on-wall button only when flag on', (t) async {
    const other = {'user_id': 9, 'user_name': 'x', 'user_fullname': 'X Y', 'friends_count': 0, 'friendship': 'add', 'following': 'follow'};
    Future<void> pump(MoneyStatus ms) async {
      t.view.physicalSize = const Size(1200, 3000);
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
      await t.pumpWidget(ProviderScope(
        key: UniqueKey(),
        overrides: [
          profileProvider.overrideWith((ref, u) async => {'profile': other, 'posts': [], 'has_more': false}),
          moneyStatusProvider.overrideWith((ref) async => ms),
        ],
        child: const MaterialApp(home: ProfileScreen(username: 'x')),
      ));
      await t.pumpAndSettle();
    }
    await pump(const MoneyStatus(wallPosts: true));
    expect(find.byKey(const ValueKey('profile-write-wall')), findsOneWidget);
    await pump(const MoneyStatus());
    expect(find.byKey(const ValueKey('profile-write-wall')), findsNothing);
  });
}
