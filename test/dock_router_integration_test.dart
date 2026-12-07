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
              AutoRoute(page: PageInfo(n, builder: (_) => Center(child: Text(n)))),
          ],
        ),
        AutoRoute(page: PageInfo('ConversationRoute', builder: (_) => const Scaffold(body: Center(child: Text('chat'))))),
        AutoRoute(page: PageInfo('ConversationInfoRoute', builder: (_) => const Scaffold(body: Center(child: Text('info'))))),
        AutoRoute(page: PageInfo('StoryViewerRoute', builder: (_) => const Scaffold(backgroundColor: Colors.black, body: Center(child: Text('story'))))),
        AutoRoute(page: PageInfo('OtherRoute', builder: (_) => const Scaffold(body: Center(child: Text('other'))))),
      ];
}

class _Shell extends StatelessWidget {
  const _Shell();
  @override
  Widget build(BuildContext context) => AutoTabsScaffold(
        extendBody: true,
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
  late TestRouter router;
  late DockRouteSignal signal;
  Future<void> boot(WidgetTester t) async {
    router = TestRouter();
    signal = DockRouteSignal();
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
          activeIndex: () => const {'ConversationRoute', 'ConversationInfoRoute'}.contains(router.topRoute.name) ? 1 : null,
          child: child ?? const SizedBox.shrink(),
        );
      },
    ));
    await t.pumpAndSettle();
  }

  Future<void> go(WidgetTester t, String name) async {
    router.push(PageRouteInfo(name));
    await t.pumpAndSettle();
  }

  testWidgets('shell: exactly one dock; tab switches keep one', (t) async {
    await boot(t);
    expect(find.byType(FloatingDock), findsOneWidget);
    for (var i = 0; i < 12; i++) {
      shellTabs!.setActiveIndex(i % 5);
      await t.pumpAndSettle();
      expect(find.byType(FloatingDock), findsOneWidget, reason: 'tab switch $i');
    }
  });

  testWidgets('chat and chat info over the shell: still exactly one visible dock; back to shell: one', (t) async {
    await boot(t);
    for (final n in ['ConversationRoute', 'ConversationInfoRoute']) {
      await go(t, n);
      expect(find.byType(FloatingDock), findsOneWidget, reason: '$n shows one dock (overlay), shell dock is covered');
      router.maybePop();
      await t.pumpAndSettle();
      expect(find.byType(FloatingDock), findsOneWidget, reason: 'after back from $n');
      expect(router.stack.length, 1, reason: 'back on the shell');
    }
  });

  testWidgets('a story over the shell shows no dock at all (M71-P); back on the shell: one', (t) async {
    await boot(t);
    await go(t, 'StoryViewerRoute');
    expect(find.byType(FloatingDock), findsNothing, reason: 'a story fills the screen');
    router.maybePop();
    await t.pumpAndSettle();
    expect(find.byType(FloatingDock), findsOneWidget, reason: 'back on the shell');
    expect(router.stack.length, 1);
  });

  testWidgets('route without the dock (Other) shows none over it; 15 repeated chat/story pushes and pops leave one', (t) async {
    await boot(t);
    await go(t, 'OtherRoute');
    expect(router.topRoute.name, 'OtherRoute');
    expect(find.byType(FloatingDock), findsNothing, reason: 'covered shell dock is offstage and no overlay dock');
    router.maybePop();
    await t.pumpAndSettle();
    for (var i = 0; i < 15; i++) {
      final story = i.isOdd;
      await go(t, story ? 'StoryViewerRoute' : 'ConversationRoute');
      expect(find.byType(FloatingDock), story ? findsNothing : findsOneWidget, reason: 'push $i');
      shellTabs!.setActiveIndex(i % 5);
      router.maybePop();
      await t.pumpAndSettle();
      expect(find.byType(FloatingDock), findsOneWidget, reason: 'pop $i');
    }
    expect(router.stack.length, 1, reason: 'nothing left on the stack');
  });

  testWidgets('tapping the dock inside a chat pops to the shell and selects the tab; one dock throughout', (t) async {
    await boot(t);
    await go(t, 'ConversationRoute');
    final overlayDock = find.byType(FloatingDock);
    expect(overlayDock, findsOneWidget);
    await t.tapAt(t.getCenter(overlayDock) + const Offset(-120, 0));
    await t.pumpAndSettle();
    expect(router.stack.length, 1, reason: 'back on the shell');
    expect(find.byType(FloatingDock), findsOneWidget);
  });

  testWidgets('chat pushed twice quickly (double tap): one dock while open and after both pops', (t) async {
    await boot(t);
    router.push(const PageRouteInfo('ConversationRoute'));
    router.push(const PageRouteInfo('ConversationRoute'));
    await t.pumpAndSettle();
    expect(find.byType(FloatingDock), findsOneWidget);
    router.popUntil((r) => r.settings.name == 'MainRoute');
    await t.pumpAndSettle();
    expect(find.byType(FloatingDock), findsOneWidget);
    expect(router.stack.length, 1);
  });

  testWidgets('idle: after route changes settle no frame stays scheduled (no rebuild loop); replace and remove keep one dock', (t) async {
    await boot(t);
    await go(t, 'ConversationRoute');
    expect(t.binding.hasScheduledFrame, isFalse, reason: 'idle with the overlay dock on');
    router.replace(const PageRouteInfo('StoryViewerRoute'));
    await t.pumpAndSettle();
    expect(find.byType(FloatingDock), findsNothing, reason: 'replaced chat by story: a story has no dock');
    expect(router.stack.length, 2);
    router.removeLast();
    await t.pumpAndSettle();
    expect(router.stack.length, 1);
    expect(find.byType(FloatingDock), findsOneWidget, reason: 'removed top');
    expect(t.binding.hasScheduledFrame, isFalse, reason: 'idle on the shell');
    final before = signal.tick.value;
    await t.pump(const Duration(seconds: 5));
    expect(signal.tick.value, before, reason: 'no ticks while nothing navigates');
  });
}
