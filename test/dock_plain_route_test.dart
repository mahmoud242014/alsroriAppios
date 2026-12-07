import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/screens/main/main_screen.dart';
import 'package:alsrori_app/widgets/root_dock_overlay.dart';

/// Real auto_route stack + AutoTabsScaffold + FloatingDock + RootDockOverlay wired the way main.dart and
/// main_screen.dart wire them (same route names, same showOn/activeIndex rules, same shellTabs/dockSelect/
/// dockPopToMain globals). The pages are plain stand-ins, so this proves dock placement logic, not the real screens.
class TestRouter extends RootStackRouter {
  @override
  RouteType get defaultRouteType => const RouteType.material();
  @override
  List<AutoRoute> get routes => [
        AutoRoute(
          page: PageInfo('MainRoute', builder: (_) => const _Shell()),
          initial: true,
          children: [
            for (final n in ['T0', 'T1', 'T2', 'T3', 'T4'])
              AutoRoute(page: PageInfo(n, builder: (rd) => n=='T0' ? Builder(builder: (c) => Center(child: Column(mainAxisSize: MainAxisSize.min, children: [ElevatedButton(key: const Key('push_plain'), onPressed: () => Navigator.of(c).push(MaterialPageRoute(builder: (_) => const Scaffold(backgroundColor: Colors.black, body: Center(child: Text('viewer'))))), child: const Text('plain')), ElevatedButton(key: const Key('push_root'), onPressed: () => Navigator.of(c, rootNavigator: true).push(MaterialPageRoute(builder: (_) => const Scaffold(backgroundColor: Colors.black, body: Center(child: Text('viewer'))))), child: const Text('root'))]))) : Center(child: Text(n)))),
          ],
        ),
        AutoRoute(page: PageInfo('ConversationRoute', builder: (_) => Scaffold(body: Center(child: Builder(builder: (c) => ElevatedButton(key: const Key('chat_photo'), onPressed: () => Navigator.of(c).push(MaterialPageRoute(builder: (_) => const Scaffold(backgroundColor: Colors.black, body: Center(child: Text('viewer'))))), child: const Text('chat'))))))),
        AutoRoute(page: PageInfo('ConversationInfoRoute', builder: (_) => const Scaffold(body: Center(child: Text('info'))))),
                AutoRoute(page: PageInfo('StoryViewerRoute', builder: (_) => Scaffold(backgroundColor: Colors.black, body: Center(child: Builder(builder: (c) => ElevatedButton(key: const Key('story_open'), onPressed: () => Navigator.of(c).push(MaterialPageRoute(builder: (_) => const Scaffold(backgroundColor: Colors.black, body: Center(child: Text('viewer'))))), child: const Text('story'))))))),
        AutoRoute(page: PageInfo('OtherRoute', builder: (_) => const Scaffold(body: Center(child: Text('other'))))),
      ];
}

class _Shell extends StatelessWidget {
  const _Shell();
  @override
  Widget build(BuildContext context) => AutoTabsScaffold(
        extendBody: true,
        transitionBuilder: (context, child, animation) => FadeTransition(
          opacity: animation,
          child: ShellDockInset(child: child),
        ),
        routes: [for (final n in ['T0', 'T1', 'T2', 'T3', 'T4']) PageRouteInfo(n)],
        bottomNavigationBuilder: (_, tabsRouter) {
          shellTabs = tabsRouter;
          return FloatingDock(
            activeIndex: tabsRouter.activeIndex,
            avatarUrl: null,
            onSelect: dockSelect,
            messagesCounter: '0',
            notificationsCounter: '0',
          );
        },
      );
}

void main() {
  Future<TestRouter> boot(WidgetTester t) async {
    final router = TestRouter();
    final signal = DockRouteSignal();
    t.view.physicalSize = const Size(360, 700);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp.router(
      routerConfig: router.config(navigatorObservers: () => [signal]),
      builder: (context, child) {
        dockPopToMain = () => router.popUntil((r) => r.settings.name == 'MainRoute');
        return RootDockOverlay(
          listenable: Listenable.merge([router, signal.tick]),
          showOn: () => dockOverlayShows(router.topRoute.name, signal),
          user: const {},
          child: child ?? const SizedBox.shrink(),
        );
      },
    ));
    await t.pumpAndSettle();
    return router;
  }

  int docks() => find.byType(FloatingDock).evaluate().length;

  for (final c in [('ConversationRoute', 'chat_photo')]) {
    testWidgets('${c.$1}: a plain route (photo/video/reels viewer) pushed over it has no dock; back shows one dock again', (t) async {
      final r = await boot(t);
      r.push(PageRouteInfo(c.$1));
      await t.pumpAndSettle();
      expect(docks(), 1, reason: 'dock over the ${c.$1} itself');
      await t.tap(find.byKey(Key(c.$2)));
      await t.pumpAndSettle();
      expect(find.text('viewer'), findsOneWidget);
      expect(docks(), 0, reason: 'viewer is full screen, no dock over it');
      Navigator.of(t.element(find.text('viewer'))).pop();
      await t.pumpAndSettle();
      expect(find.text('viewer'), findsNothing);
      expect(docks(), 1, reason: 'back on ${c.$1}: one dock');
    });
  }

  testWidgets('StoryViewerRoute: a full-screen story has no dock, and a plain route over it neither; back on the shell shows one', (t) async {
    final r = await boot(t);
    r.push(const PageRouteInfo('StoryViewerRoute'));
    await t.pumpAndSettle();
    expect(docks(), 0, reason: 'a story fills the screen: no dock over it (M71-P)');
    await t.tap(find.byKey(const Key('story_open')));
    await t.pumpAndSettle();
    expect(find.text('viewer'), findsOneWidget);
    expect(docks(), 0, reason: 'a plain route over a story has no dock either');
    Navigator.of(t.element(find.text('viewer'))).pop();
    await t.pumpAndSettle();
    expect(find.text('viewer'), findsNothing);
    expect(docks(), 0, reason: 'back on the story: still no dock');
    r.maybePop();
    await t.pumpAndSettle();
    expect(docks(), 1, reason: 'back on the shell: one dock');
  });

  testWidgets('a dialog over a chat hides the overlay dock and it returns after closing', (t) async {
    final r = await boot(t);
    r.push(const PageRouteInfo('ConversationRoute'));
    await t.pumpAndSettle();
    final ctx = t.element(find.byKey(const Key('chat_photo')));
    showDialog(context: ctx, builder: (_) => const AlertDialog(title: Text('dlg')));
    await t.pumpAndSettle();
    expect(find.text('dlg'), findsOneWidget);
    expect(docks(), 0);
    Navigator.of(t.element(find.text('dlg'))).pop();
    await t.pumpAndSettle();
    expect(docks(), 1);
  });

  testWidgets('shell tab page: a plain route over the shell has no dock, popping restores the shell dock only', (t) async {
    await boot(t);
    expect(docks(), 1);
    final q = t.widget<MediaQuery>(find.descendant(of: find.byKey(const Key('shell_dock_inset')), matching: find.byType(MediaQuery)).first);
    expect(q.data.padding.bottom, RootDockOverlay.barHeight, reason: 'dock height is bottom padding for scroll views');
    await t.tap(find.byKey(const Key('push_plain')));
    await t.pumpAndSettle();
    expect(docks(), 0);
    Navigator.of(t.element(find.text('viewer'))).pop();
    await t.pumpAndSettle();
    expect(docks(), 1);
  });
}
