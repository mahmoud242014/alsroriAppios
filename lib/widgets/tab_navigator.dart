import 'package:flutter/material.dart';
import '../utilities/keyboard_dismiss.dart';

/// Which section of the home tab is on top, so the floating bottom bar can
/// highlight it. null = the feed itself.
final ValueNotifier<String?> homeSection = ValueNotifier<String?>(null);

/// Navigator key of the home tab. Screens opened from the home tab are pushed
/// here (not on the app root), so the floating bottom bar stays visible.
final GlobalKey<NavigatorState> homeNavigatorKey =
    GlobalKey<NavigatorState>(debugLabel: 'homeNavigator');

/// Route name for screens that fill the whole display (photo viewer, video player, reels
/// opened from a post). On the home tab they hide the floating bottom bar so it does not
/// sit over the picture or the video controls.
const String kMediaRoute = '/media';

/// True while a [kMediaRoute] screen is on top of the home tab.
final ValueNotifier<bool> homeFullScreen = ValueNotifier<bool>(false);

Route<T> mediaRoute<T>(WidgetBuilder builder) => MaterialPageRoute<T>(
    settings: const RouteSettings(name: kMediaRoute), builder: builder);

class _SectionObserver extends NavigatorObserver {
  void _sync(Route<dynamic>? top) {
    final name = top?.settings.name;
    // Notify after the frame: observers fire during navigation.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      homeFullScreen.value = name == kMediaRoute;
      homeSection.value =
          (name == null || name == '/' || name == kMediaRoute) ? null : name;
    });
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _sync(route);
  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _sync(previousRoute);
  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _sync(previousRoute);
  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) =>
      _sync(newRoute);
}

/// Gives a tab its own Navigator so screens opened inside it keep the
/// floating bottom bar, and wires the system back button to it.
class TabNavigator extends StatelessWidget {
  final WidgetBuilder root;
  final GlobalKey<NavigatorState> navigatorKey;
  final bool trackSection;
  const TabNavigator(
      {super.key,
      required this.root,
      required this.navigatorKey,
      this.trackSection = true});

  @override
  Widget build(BuildContext context) {
    return BackButtonListener(
      onBackButtonPressed: () async {
        final nav = navigatorKey.currentState;
        if (nav != null && nav.canPop()) {
          nav.pop();
          return true;
        }
        return false;
      },
      child: Navigator(
        key: navigatorKey,
        observers: [
          if (trackSection) _SectionObserver(),
          KeyboardDismissObserver()
        ],
        onGenerateRoute: (_) => MaterialPageRoute(
            settings: const RouteSettings(name: '/'), builder: root),
      ),
    );
  }
}

/// Opens [page] on the home tab's navigator, replacing any section already
/// open so the stack never grows from bottom-bar taps.
void openHomeSection(String name, WidgetBuilder page) {
  final nav = homeNavigatorKey.currentState;
  if (nav == null) return;
  if (homeSection.value == name) return;
  nav.popUntil((r) => r.isFirst);
  nav.push(
      MaterialPageRoute(settings: RouteSettings(name: name), builder: page));
}

void closeHomeSections() {
  homeNavigatorKey.currentState?.popUntil((r) => r.isFirst);
}
