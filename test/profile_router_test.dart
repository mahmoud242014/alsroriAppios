import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/providers/feed_provider.dart';
import 'package:alsrori_app/routes/router.gr.dart' show ConversationRoute, ConversationRouteArgs;
import 'package:alsrori_app/screens/feed/profile_screen.dart';
import 'support/highlights_stub.dart';

/// Real auto_route stack with the REAL generated ConversationRoute (name and args) and a stand-in
/// page for it: proves the profile's default opener pushes the route the contacts list uses, with
/// the id and the header user map. It does not build the real ConversationScreen.
ConversationRouteArgs? seen;

class _R extends RootStackRouter {
  @override
  RouteType get defaultRouteType => const RouteType.material();
  @override
  List<AutoRoute> get routes => [
        AutoRoute(page: PageInfo('ProfileHost', builder: (_) => const ProfileScreen(username: 'x')), initial: true),
        AutoRoute(
            page: PageInfo('ConversationRoute', builder: (data) {
          seen = data.argsAs<ConversationRouteArgs>();
          return const Scaffold(body: Text('chat-standin'));
        })),
      ];
}

void main() {
  setUp(() => stubHighlights());
  testWidgets('profile Message pushes ConversationRoute with the user id and a complete header map', (t) async {
    seen = null;
    final r = _R();
    await t.pumpWidget(ProviderScope(
      overrides: [
        profileProvider.overrideWith((ref, u) async => {
              'profile': {'user_id': 9, 'user_name': 'x', 'user_fullname': 'X Y', 'user_picture': 'https://e.test/p.jpg', 'friends_count': 0, 'friendship': 'add', 'following': 'follow'},
              'posts': [],
              'has_more': false,
            })
      ],
      child: MaterialApp.router(routerConfig: r.config()),
    ));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('profile_secondary_action')));
    await t.pumpAndSettle();
    expect(find.text('chat-standin'), findsOneWidget);
    expect(seen, isNotNull);
    expect(seen!.userId, '9');
    expect(seen!.user, {'user_id': '9', 'user_fullname': 'X Y', 'user_picture': 'https://e.test/p.jpg', 'user_is_online': '0', 'user_last_seen': ''});
    expect(r.topRoute.name, 'ConversationRoute');
  });
}
