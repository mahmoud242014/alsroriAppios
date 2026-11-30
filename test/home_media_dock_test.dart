import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/widgets/tab_navigator.dart';

void main() {
  testWidgets('home tab: a media route hides the shell bar, any other pushed screen and the dock sections keep it, pop restores it', (t) async {
    final key = homeNavigatorKey;
    await t.pumpWidget(MaterialApp.router(
        routerDelegate: _D(Scaffold(
            body: TabNavigator(navigatorKey: key, root: (_) => const Text('feed')))),
        routeInformationParser: _P()));
    Future<void> settle() async {
      await t.pumpAndSettle();
      await t.pump();
    }

    expect(homeFullScreen.value, false);
    key.currentState!.push(mediaRoute((_) => const Text('photo')));
    await settle();
    expect(homeFullScreen.value, true);
    key.currentState!.pop();
    await settle();
    expect(homeFullScreen.value, false);
    key.currentState!.push(MaterialPageRoute(builder: (_) => const Text('profile')));
    await settle();
    expect(homeFullScreen.value, false, reason: 'ordinary screens keep the bar');
    key.currentState!.pop();
    await settle();
    openHomeSection('reels', (_) => const Text('reels'));
    await settle();
    expect(homeFullScreen.value, false, reason: 'dock reels section keeps the bar');
    expect(homeSection.value, 'reels');
    closeHomeSections();
    key.currentState!.push(mediaRoute((_) => const Text('watch')));
    await settle();
    expect(homeFullScreen.value, true);
    expect(homeSection.value, isNull, reason: 'no dock highlight for media');
    closeHomeSections();
    await settle();
    expect(homeFullScreen.value, false);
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
