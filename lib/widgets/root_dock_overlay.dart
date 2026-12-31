import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import '../routes/router.gr.dart';
import '../screens/feed/profile_screen.dart';
import '../screens/main/main_screen.dart';
import 'account_switcher.dart';
import 'tab_navigator.dart' show kMediaRoute, mediaRouteOnScreen;
import '../utilities/dock_metrics.dart' show kDockBarHeight;
import '../utilities/page_unread.dart' show activePageUnread, bellBadge;
import '../providers/identity_provider.dart' show activePageId;

/// Shows the floating bottom bar over screens that live above the shell
/// (chat conversation, story viewer) and reserves its height, so message
/// inputs and media controls are never covered. Hidden while the keyboard is
/// open.
class RootDockOverlay extends StatefulWidget {
  final Listenable listenable;
  final bool Function() showOn;
  final Map user;
  /// Which bar item is current for the screen on top (null = the shell's tab).
  final int? Function()? activeIndex;
  final Widget child;
  const RootDockOverlay({super.key, required this.listenable, required this.showOn, required this.user, required this.child, this.activeIndex});

  static const double barHeight = kDockBarHeight; // 64 bar + 14 gap

  @override
  State<RootDockOverlay> createState() => _RootDockOverlayState();
}

class _RootDockOverlayState extends State<RootDockOverlay> {
  bool? _built;
  bool _check = false;

  /// The router can notify before its top route is final (a pop notifies, then the stack settles).
  /// So after every build the answer is asked again once the frame is done, and a changed answer
  /// rebuilds. Without this the overlay dock could stay on screen next to the shell's own dock.
  void _recheck() {
    if (_check) return;
    _check = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _check = false;
      if (mounted && widget.showOn() != _built) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    final listenable = widget.listenable;
    final showOn = widget.showOn;
    final user = widget.user;
    final child = widget.child;
    final activeIndex = widget.activeIndex;
    const barHeight = RootDockOverlay.barHeight;
    return AnimatedBuilder(
      animation: Listenable.merge([listenable, floatingLayerOpen]),
      builder: (context, _) {
        final show = showOn();
        _built = show;
        _recheck();
        final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
        if (!show) return child;
        final safe = MediaQuery.paddingOf(context).bottom;
        final reserve = keyboard ? 0.0 : barHeight + safe;
        String c(String k) => (user.isNotEmpty && user[k] != null) ? user[k].toString() : '0';
        return Stack(children: [
          // Edge to edge: the screen fills the display; the dock floats over it and scroll views
          // get its height as bottom padding.
          Positioned.fill(
            child: MediaQuery(
              data: MediaQuery.of(context).copyWith(
                  padding: MediaQuery.of(context).padding.copyWith(bottom: keyboard ? MediaQuery.of(context).padding.bottom : reserve)),
              child: child,
            ),
          ),
          if (!keyboard)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Material(
                type: MaterialType.transparency,
                child: DockSlide(
                    child: FloatingDock(
                  activeIndex: activeIndex?.call() ?? shellTabs?.activeIndex ?? 0,
                  avatarUrl: (user.isNotEmpty && user['user_picture'] != null) ? user['user_picture'].toString() : null,
                  onSelect: dockSelect,
                  onAccountPress: () {
                    final uname = (user['user_name'] ?? '').toString();
                    if (uname.isEmpty) {
                      /* nothing to open a profile with: show the switcher rather than doing nothing */
                      showAccountSwitcher(
                        context,
                        onAddAccount: () => context.router.push(const SignInRoute()),
                        onSwitched: (_) => context.router.replaceAll([const MainRoute()]),
                      );
                      return;
                    }
                    Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => ProfileScreen(username: uname)));
                  },
                  onAccountLongPress: () => showAccountSwitcher(
                    context,
                    onAddAccount: () => context.router.push(const SignInRoute()),
                    onSwitched: (_) => context.router.replaceAll([const MainRoute()]),
                  ),
                  messagesCounter: c('user_live_messages_counter'),
                  notificationsCounter: bellBadge(
                      personCounter: c('user_live_notifications_counter'),
                      pageUnread: activePageUnread.value,
                      activePage: activePageId),
                )),
              ),
            ),
        ]);
      },
    );
  }
}

/// Tells the root dock when the root navigator pushed, popped, replaced or removed a route.
/// The router itself does not always notify on a pop, which left the overlay dock on screen
/// next to the shell's own dock. The tick is bumped after the frame so listeners never rebuild
/// during a build.
class DockRouteSignal extends NavigatorObserver {
  final ValueNotifier<int> tick = ValueNotifier<int>(0);

  /// The route on top of the root navigator, tracked from the observer callbacks.
  Route? top;

  /// True while a route that is not a router page (a plain MaterialPageRoute such as a photo viewer,
  /// a video, reels or a profile, or a dialog or sheet) sits on top. Router pages carry their route name
  /// in settings; plain routes have none. The router's own top route does not change when such a
  /// route is pushed, so without this the overlay dock was drawn over photos, videos and reels
  /// opened from a chat or a story.
  bool get plainOnTop => top != null &&
      (top!.settings.name == null || top!.settings.name == kMediaRoute);

  void _bump() {
    final b = WidgetsBinding.instance;
    b.addPostFrameCallback((_) => tick.value++);
    b.scheduleFrame();
  }
  @override
  void didPush(Route route, Route? previousRoute) { top = route; _bump(); }
  @override
  void didPop(Route route, Route? previousRoute) { top = previousRoute; _bump(); }
  @override
  void didRemove(Route route, Route? previousRoute) { if (identical(top, route)) top = previousRoute; _bump(); }
  @override
  void didReplace({Route? newRoute, Route? oldRoute}) { if (identical(top, oldRoute)) top = newRoute; _bump(); }
}

/// True while a floating layer of the app's own (the reaction strip) is open: the bar steps out of
/// the way, so the strip is never drawn under it.
final ValueNotifier<bool> floatingLayerOpen = ValueNotifier<bool>(false);

/// Router pages over which the shell's bar is drawn by the overlay.
/* A story fills the screen, so it is not in this set (M71-P): the dock is drawn over a chat and
   chat info only. A story and a reel both hide it. */
const Set<String> dockOverlayRoutes = {'ConversationRoute', 'ConversationInfoRoute'};

/// The overlay dock shows only when one of those pages is really on top, not when a plain route
/// (photo, video, reels, profile, dialog) was pushed over it.
bool dockOverlayShows(String? topRouterRoute, DockRouteSignal signal) =>
    dockOverlayRoutes.contains(topRouterRoute) &&
    !floatingLayerOpen.value &&
    !signal.plainOnTop &&
    /* never over a reel, photo or video that fills the screen (M71-O) */
    !mediaRouteOnScreen();

/// Every push and pop on the root navigator. The shell dock listens to it: a pop back onto a media
/// screen does not change homeFullScreen, and the dock used to stay drawn over the reel after it.
final DockRouteSignal dockRouteSignal = DockRouteSignal();
