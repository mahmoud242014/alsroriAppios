import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/screens/main/main_screen.dart';
import 'package:alsrori_app/widgets/root_dock_overlay.dart';
import 'package:alsrori_app/widgets/tab_navigator.dart';

/// The shell's dock inset: tab content stops above the floating dock; the inset
/// collapses exactly while a media route fills the home tab (dock hidden).
final _off = ValueNotifier<bool>(false);

void main() {
  double inset(WidgetTester t) {
    /* edge to edge: nothing is reserved; the dock height arrives as media-query bottom padding */
    final q = t.widget<MediaQuery>(find.descendant(
        of: find.byKey(const Key('shell_dock_inset'), skipOffstage: false),
        matching: find.byType(MediaQuery, skipOffstage: false),
        skipOffstage: false).first);
    return q.data.padding.bottom;
  }

  testWidgets('dock height reaches scroll views as bottom padding (nothing reserved)', (t) async {
    t.view.physicalSize = const Size(360, 700);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(const MaterialApp(
        home: Scaffold(body: ShellDockInset(child: Center(child: Text('tab'))))));
    await t.pumpAndSettle();
    await t.pump(); /* the post-frame visibility check */
    expect(inset(t), RootDockOverlay.barHeight,
        reason: 'safe area is 0 in tests, so the reserve is the bar height');
    expect(t.getSize(find.byType(Center).first).height, 700, reason: 'content fills the whole screen, nothing reserved under the dock');
  });

  testWidgets('a media route on the home tab collapses the inset, popping restores it',
      (t) async {
    t.view.physicalSize = const Size(360, 700);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final key = homeNavigatorKey;
    _off.value = false;
    await t.pumpWidget(MaterialApp.router(
        routerDelegate: _D(Scaffold(
            body: ValueListenableBuilder<bool>(
                valueListenable: _off,
                builder: (c, off, child) => Offstage(
                    offstage: off,
                    child: TickerMode(
                        enabled: !off,
                        child: ShellDockInset(
                            child: TabNavigator(
                                navigatorKey: key,
                                root: (_) => const Text('feed')))))))),
        routeInformationParser: _P()));
    Future<void> settle() async {
      await t.pumpAndSettle();
      await t.pump();
    }

    await settle();
    expect(inset(t), RootDockOverlay.barHeight);
    key.currentState!.push(mediaRoute((_) => const Text('photo')));
    await settle();
    expect(homeFullScreen.value, true);
    expect(inset(t), 0, reason: 'dock hidden behind full-screen media: no strip');
    /* The media is alive but its tab went off stage (tab switch): the dock
       shows on the new tab, so the reserve must come back even though
       homeFullScreen is still true. */
    _off.value = true;
    await settle();
    expect(homeFullScreen.value, true, reason: 'media still alive on the hidden tab');
    expect(inset(t), RootDockOverlay.barHeight,
        reason: 'tab off stage: dock shown, reserve back');
    _off.value = false;
    await settle();
    expect(inset(t), 0, reason: 'tab back, media on screen again');
    key.currentState!.pop();
    await settle();
    expect(inset(t), RootDockOverlay.barHeight, reason: 'dock back: reserve back');
  });
}

class _P extends RouteInformationParser<int> {
  @override
  Future<int> parseRouteInformation(RouteInformation i) async => 0;
}

class _D extends RouterDelegate<int> with ChangeNotifier, PopNavigatorRouterDelegateMixin<int> {
  final Widget w;
  _D(this.w);
  @override
  final navigatorKey = GlobalKey<NavigatorState>();
  @override
  Widget build(BuildContext c) => Navigator(key: navigatorKey, pages: [MaterialPage(child: w)], onDidRemovePage: (_) {});
  @override
  Future<void> setNewRoutePath(int c) async {}
}
