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

/// True while any [kMediaRoute] screen is alive, on any tab or on the app root. The shell dock
/// hides while it is true. Tracked by the route itself (see [MediaPageRoute]) so every tab
/// navigator is covered, including the nested ones the Profile and Contacts tabs use.
/// (The name is kept from when only the home tab was covered.)
final ValueNotifier<bool> homeFullScreen = ValueNotifier<bool>(false);

int _mediaRoutesAlive = 0;

/// Live media routes. The shell dock hides only for one that is on screen: a route kept alive
/// under an inactive tab does not hide the dock of the tab the user is looking at.
final Set<MediaPageRoute> _liveMediaRoutes = <MediaPageRoute>{};

@visibleForTesting
int get debugMediaRoutesAlive => _mediaRoutesAlive;

/// A context is shown unless a retained tab keeps it offstage or with its tickers off.
bool _shown(BuildContext c) {
  var shown = TickerMode.of(c);
  if (!shown) return false;
  c.visitAncestorElements((e) {
    final w = e.widget;
    /* IndexedStack keeps a retained tab alive with focus excluded; a covered route is offstage */
    if ((w is Offstage && w.offstage) || (w is ExcludeFocus && w.excluding)) {
      shown = false;
      return false;
    }
    return true;
  });
  return shown;
}

/// Screens that are not routes of their own (the Reels section) but must fill the screen with the dock hidden.
final Set<BuildContext> _dockHiders = <BuildContext>{};

/// Wrap a full-screen section in this: while it is on screen the floating dock is hidden, exactly as for a
/// media route, and it returns when the section is closed or covered by another tab.
class HidesDock extends StatefulWidget {
  final Widget child;
  const HidesDock({super.key, required this.child});

  @override
  State<HidesDock> createState() => _HidesDockState();
}

class _HidesDockState extends State<HidesDock> {
  @override
  void initState() {
    super.initState();
    _dockHiders.add(context);
    _mediaRoutesChanged(1);
  }

  @override
  void dispose() {
    _dockHiders.remove(context);
    _mediaRoutesChanged(-1);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// True when a live media route is shown (its subtree is not under a disabled-ticker tab).
bool mediaRouteOnScreen() {
  for (final c in _dockHiders) {
    if (c.mounted && _shown(c)) return true;
  }
  for (final r in _liveMediaRoutes) {
    final c = r.subtreeContext;
    if (c == null) continue;
    if (!c.mounted) continue;
    if (_shown(c)) return true;
  }
  return false;
}

void _mediaRoutesChanged(int delta) {
  _mediaRoutesAlive += delta;
  if (_mediaRoutesAlive < 0) _mediaRoutesAlive = 0;
  /* routes install and dispose while the navigator builds: notify after the frame */
  WidgetsBinding.instance.addPostFrameCallback((_) {
    homeFullScreen.value = _mediaRoutesAlive > 0;
  });
  WidgetsBinding.instance.ensureVisualUpdate();
}

class MediaPageRoute<T> extends MaterialPageRoute<T> {
  MediaPageRoute({required super.builder})
      : super(settings: const RouteSettings(name: kMediaRoute));

  bool _counted = false;

  void _release() {
    if (!_counted) return;
    _counted = false;
    _liveMediaRoutes.remove(this);
    _mediaRoutesChanged(-1);
  }

  @override
  void install() {
    super.install();
    if (!_counted) {
      _counted = true;
      _liveMediaRoutes.add(this);
      _mediaRoutesChanged(1);
    }
  }

  /* the bar returns as soon as the screen is popped, not after its exit animation */
  @override
  bool didPop(T? result) {
    final r = super.didPop(result);
    _release();
    return r;
  }

  @override
  void dispose() {
    _release();
    super.dispose();
  }
}

Route<T> mediaRoute<T>(WidgetBuilder builder) => MediaPageRoute<T>(builder: builder);

class _SectionObserver extends NavigatorObserver {
  void _sync(Route<dynamic>? top) {
    final name = top?.settings.name;
    // Notify after the frame: observers fire during navigation.
    WidgetsBinding.instance.addPostFrameCallback((_) {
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
void openHomeSection(String name, WidgetBuilder page, {bool force = false}) {
  final nav = homeNavigatorKey.currentState;
  if (nav == null) return;
  if (homeSection.value == name && !force) return;
  nav.popUntil((r) => r.isFirst);
  nav.push(
      MaterialPageRoute(settings: RouteSettings(name: name), builder: page));
}

void closeHomeSections() {
  homeNavigatorKey.currentState?.popUntil((r) => r.isFirst);
}
