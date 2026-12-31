import '../../utilities/app_icon_service.dart';
import '../../utilities/speaking_identity.dart';
import '../../utilities/keyboard_dismiss.dart';
import 'dart:ui';
import 'dart:async';
import 'package:flutter/material.dart';

// Import Third Party Packages
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:auto_route/auto_route.dart';

// Import App Files
import '../../common/config.dart';
import '../../routes/router.gr.dart';
import '../../providers/app_provider.dart';
import '../../providers/system_provider.dart';
import '../../providers/user_provider.dart';
import '../../providers/identity_provider.dart' show activeIdentityProvider, activePageId;
import '../../providers/page_unread_provider.dart';
import '../../utilities/page_unread.dart'
    show PageBellWatcher, activePageUnread, bellBadge;
//import '../../providers/socket_provider.dart';
import '../../utilities/chat_socket.dart';
import '../../utilities/functions.dart';
import '../../utilities/push/push_registration.dart';
import '../../utilities/push/push_service.dart';
import '../../providers/feed_provider.dart';
import '../../utilities/notification_seen.dart';
import '../../widgets/tab_navigator.dart';
import '../../widgets/root_dock_overlay.dart'
    show RootDockOverlay, dockRouteSignal;
import 'package:easy_localization/easy_localization.dart';
import '../feed/reels_screen.dart';
import '../feed/space_screen.dart';
import '../feed/explore_screen.dart';
import '../feed/live_tab.dart' show LiveHomeScreen;
import '../feed/profile_screen.dart';
import '../../widgets/account_switcher.dart';
import '../../widgets/family_badge.dart';

enum DockItem { home, reels, explore, live, chats, notifications, account }

/// The tabs router of the shell, registered while the shell is on screen, so
/// the bar can also be shown over root-level screens (chat, story viewer).
TabsRouter? shellTabs;

/// Set by the app: closes root-level screens back to the shell.
VoidCallback? dockPopToMain;

/// Handles a tap on the floating bar from anywhere in the app.
void dockSelect(DockItem item) {
  dockPopToMain?.call();
  final tabs = shellTabs;
  switch (item) {
    case DockItem.home:
      closeHomeSections();
      tabs?.setActiveIndex(0);
      break;
    case DockItem.reels:
      tabs?.setActiveIndex(0);
      /* the dock stays: the reference shows the bottom bar with the reels tab lit, and the reels
         screen already clears its height at the bottom. A reel opened from a post is a media route
         and still takes the whole screen, as does a call and the live room. */
      openHomeSection('reels', (_) => const ReelsScreen());
      break;
    case DockItem.explore:
      /* the storefront in the bar is the market, and the explore screen opens on its live tab by
         default: a tap on the shop that landed on «مباشر» is what he reported. The market tab is
         the one the site titles «سوق المنتجات», and a fresh push is what makes the tab change when
         the section is already open. */
      tabs?.setActiveIndex(0);
      openHomeSection('explore', (_) => const ExploreScreen(initialTab: 'product'), force: true);
      break;
    case DockItem.live:
      /* the live section, one tap from anywhere: he went looking for it and found nothing */
      tabs?.setActiveIndex(0);
      openHomeSection('live', (_) => const LiveHomeScreen());
      break;
    case DockItem.chats:
      tabs?.setActiveIndex(1);
      break;
    case DockItem.notifications:
      tabs?.setActiveIndex(2);
      break;
    case DockItem.account:
      tabs?.setActiveIndex(4);
      break;
  }
}

@RoutePage()
class MainScreen extends ConsumerStatefulWidget {
  static const routeName = '/main';

  const MainScreen({super.key});

  @override
  ConsumerState<MainScreen> createState() => _MainScreenState();
}

/// One observer for the whole app: the shell can be rebuilt, the listener cannot stack.
bool _watchingPushSubscription = false;

class _MainScreenState extends ConsumerState<MainScreen> {
  Timer? heartbeatTimer;
  PageBellWatcher? pageBell;
  int? _previousIndex;
  //late final socket;

  // API Call: resetChatsCounter
  Future<void> resetChatsCounter() async {
    await sendAPIRequest(
      'data/reset',
      method: 'POST',
      body: {
        'reset': 'messages',
      },
    );
  }

  // POST data/reset (as the site does when notifications are opened). The badge and
  // list change only after the server confirmed; on failure they stay as they were.
  Future<void> resetNotificationsCounter() async {
    final ok = await markNotificationsSeen(
        (e, b) => sendAPIRequest(e, method: 'POST', body: b));
    if (!ok || !mounted) return;
    ref
        .read(userProvider.notifier)
        .update('user_live_notifications_counter', "0");
    ref.invalidate(notificationsProvider);
  }

  // API Call: resetCallsCounter
  Future<void> resetCallsCounter() async {
    await sendAPIRequest(
      'data/reset',
      method: 'POST',
      body: {
        'reset': 'calls',
      },
    );
  }

  /* the permission prompt is asked once per app session, so a user map that updates often never
     nags, while a session that was not loaded yet still gets its one ask when it arrives */
  bool _pushAsked = false;

  // API Call: registerOneSignalId
  Future<void> registerOneSignalId() async {
    if (ref.read(userProvider).isEmpty) return;
    final id = await getOneSignalId(askPermission: !_pushAsked);
    _pushAsked = true;
    if (id != null && id.isNotEmpty) await sendOneSignalId(id);
    /* A device can register late, and a reinstall or a later permission grant
       gives it a new id. Tell the server again each time, or push stops after
       the first install. */
    if (_watchingPushSubscription) return;
    _watchingPushSubscription = true;
    pushService.onSubscriptionChange((changed) {
      if (changed != null && changed.isNotEmpty) sendOneSignalId(changed);
    });
  }

  // API Call: sendOneSignalId
  Future<void> sendOneSignalId(String id) async {
    if (ref.read(userProvider).isEmpty) return;
    if (ref.read(userProvider)['session_onesignal_user_id'] == id) {
      pushRegistrationState.value = PushRegistrationState.sent;
      return;
    }
    /* retried, and the outcome recorded: a write that fails quietly is a site that never sends
       anything while the phone looks fine */
    final stored = await sendPushIdToSite(id);
    if (stored) {
      ref
          .read(userProvider.notifier)
          .update('session_onesignal_user_id', id);
    }
  }

  // Heartbeat: initHeartbeat
  void initHeartbeat() {
    final $system = ref.read(systemProvider);
    final heartbeatMinutes = ($system['chat_heartbeat'] != null)
        ? int.parse($system['chat_heartbeat'])
        : 5;
    heartbeatTimer =
        Timer.periodic(Duration(seconds: heartbeatMinutes), (timer) async {
      try {
        // ignore: unused_result
        await ref.refresh(appProvider.future);
      } catch (e) {
        ScaffoldMessenger.of(context)
          ..removeCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(e.toString()),
            ),
          );
      }
    });
  }

  // _initSocket
  // Future<void> _initSocket() async {
  //   final $system = ref.read(systemProvider);
  //   if (!isTrue($system['chat_socket_enabled'])) {
  //     return;
  //   }
  //   final token = await getSharedPref('x-auth-token');
  //   socket = ref.watch(socketProvider);
  //   socket.connect(token!);
  // }

  @override
  void initState() {
    super.initState();
    initHeartbeat();
    /* a page's bell is not in the user payload the heartbeat refreshes: its number comes from
       `feed/notifications`'s page_unread rows, so it is read again while a page speaks */
    pageBell = PageBellWatcher(
      speakingAsPage: () => activePageId.trim().isNotEmpty,
      readAgain: () {
        if (mounted) ref.invalidate(pageUnreadProvider);
      },
    );
    registerOneSignalId();
    /* the account's own icon, when the site answers: it follows the member to a new phone. A
       failure leaves the phone's copy in place, which is why the result is not waited on. */
    AppIconService.loadRemote();
    _startChatPush();
    //_initSocket();
  }

  /// One realtime socket for the signed-in session: chat typing and read receipts ride
  /// on it now, and the live room and calls will use the same one. A failure here is not
  /// an error the user sees - every screen still works on the poll - so it is retried
  /// quietly on the next resume rather than thrown at the UI.
  Future<void> _startChatPush() async {
    try {
      chatPush ??= ChatSocket();
      await chatPush!.open();
    } catch (_) {/* no session yet, or the server is unreachable: the poll carries it */}
  }

  @override
  void dispose() {
    /* the socket belongs to the session, not this screen: it is closed on sign-out */
    heartbeatTimer?.cancel();
    pageBell?.dispose();
    super.dispose();
    // if (socket != null) {
    //   socket.disconnect();
    // }
  }

  @override
  Widget build(BuildContext context) {
    final $user = ref.watch(userProvider);
    final speaking = ref.watch(speakingIdentityProvider);
    /* The bell counts the speaking identity's unread. `feed/notifications` answers `page_unread`
       per administered page, and `user_live_notifications_counter` is the person's own number: read
       under a page it showed zero while the page had rows waiting. */
    final speakingPage = ref.watch(activeIdentityProvider)?.id ?? activePageId;
    activePageUnread.value =
        unreadForPage(ref.watch(pageUnreadProvider).value, speakingPage);
    /* The ask follows the signed-in user, not this screen's first frame: a session that lands on
       a deep link, or whose user payload arrives after initState, still gets it. */
    ref.listen(userProvider, (previous, next) {
      if (next.isNotEmpty) registerOneSignalId();
    });
    /* badges_visible from app/settings decides whether a family mark may be drawn anywhere; the
       rows deep inside lists read this flag rather than each reaching for the settings provider */
    familyBadgesAllowed.value =
        familyBadgesVisible(ref.read(familyFlagsProvider));
    ref.listen(familyFlagsProvider, (previous, next) {
      familyBadgesAllowed.value = familyBadgesVisible(next);
    });
    return AutoTabsScaffold(
      extendBody: true,
      /* Keep every tab's content above the floating dock: the inset wraps the
         tab body (not the dock) and collapses exactly when the dock hides. */
      transitionBuilder: (context, child, animation) => FadeTransition(
        opacity: animation,
        child: ShellDockInset(child: DockScrollWatcher(child: child)),
      ),
      routes: [
        FeedRoute(),
        ChatsRoute(),
        NotificationsRoute(),
        ContactsRouter(),
        SettingsRouter(),
      ],
      bottomNavigationBuilder: (_, tabsRouter) {
        shellTabs = tabsRouter;
        final currentIndex = tabsRouter.activeIndex;
        // Check if the user is leaving the chats tab
        if (_previousIndex == 1 && currentIndex != 1) {
          if (int.parse($user['user_live_messages_counter']) > 0) {
            resetChatsCounter();
            WidgetsBinding.instance.addPostFrameCallback((_) {
              ref
                  .read(userProvider.notifier)
                  .update('user_live_messages_counter', "0");
            });
          }
        }
        // Leaving the notifications tab: same call the site makes (marks them seen, counter 0)
        if (_previousIndex == 2 && currentIndex != 2) {
          if (int.tryParse('${$user['user_live_notifications_counter']}') !=
              0) {
            resetNotificationsCounter();
          }
        }
        // Check if the user is leaving the calls tab
        if (audioVideoCallEnabled) {
          if (_previousIndex == 1 && currentIndex != 1) {
            if (int.parse($user['user_live_calls_counter']) > 0) {
              resetCallsCounter();
              WidgetsBinding.instance.addPostFrameCallback((_) {
                ref
                    .read(userProvider.notifier)
                    .update('user_live_calls_counter', "0");
              });
            }
          }
        }
        // Update previous index for next time
        dismissKeyboardOnTabChange(_previousIndex, currentIndex);
        /* a tab switch always shows the bar again: the new tab starts at its own top. Set after
           the frame, never during a build, or the dock's listener rebuilds mid-build. */
        if (_previousIndex != currentIndex && dockScrolledAway.value) {
          WidgetsBinding.instance.addPostFrameCallback((_) => dockScrolledAway.value = false);
        }
        _previousIndex = currentIndex;
        return ShellDockGate(
            activeIndex: tabsRouter.activeIndex,
            child: DockSlide(
                child: FloatingDock(
              activeIndex: tabsRouter.activeIndex,
              /* the bar's face is the speaker's: while a page is active it is the page's logo,
                 not the person's photo */
              avatarUrl: speaking.picture.isEmpty ? null : speaking.picture,
              onSelect: dockSelect,
              onAccountPress: () {
                /* speaking as a page, the profile behind this face is the page's own screen: the
                   person's profile would be a different identity from the one on the bar */
                if (speaking.isPage) {
                  Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) =>
                          SpaceScreen(type: 'page', id: speaking.pageId)));
                  return;
                }
                final uname = ($user['user_name'] ?? '').toString();
                if (uname.isEmpty) {
                  /* nothing to open a profile with: show the switcher rather than doing nothing */
                  showAccountSwitcher(
                    context,
                    onAddAccount: () => context.router.push(const SignInRoute()),
                    onSwitched: (_) => goHome(ref, context: context),
                  );
                  return;
                }
                Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => ProfileScreen(username: uname)));
              },
              onAccountLongPress: () => showAccountSwitcher(
                context,
                onAddAccount: () => context.router.push(const SignInRoute()),
                onSwitched: (_) => goHome(ref, context: context),
                onSignedOut: (left) {
                  if (left == null) {
                    context.router.replaceAll([const SignInRoute()]);
                  }
                },
              ),
              messagesCounter: ($user.isNotEmpty &&
                      $user['user_live_messages_counter'] != null)
                  ? $user['user_live_messages_counter'].toString()
                  : "0",
              notificationsCounter: bellBadge(
                  personCounter: ($user.isNotEmpty &&
                          $user['user_live_notifications_counter'] != null)
                      ? $user['user_live_notifications_counter'].toString()
                      : "0",
                  pageUnread: activePageUnread.value,
                  activePage: speakingPage),
            )));
      },
    );
  }
}

/// True while the floating dock is tucked away because the person scrolled down.
///
/// One value for the whole app: the shell's tabs, the reel player and the screens the overlay
/// dock covers all read it, so the bar behaves the same everywhere and a tab switch never leaves
/// it stranded off screen.
final dockScrolledAway = ValueNotifier<bool>(false);

/// Feeds the dock's hide/show from the scroll of whatever it wraps.
///
/// A small threshold (24 px of travel in one direction) keeps a jittery finger or a bounce from
/// flickering the bar; reaching the top always brings it back, and a nested list never drives it
/// (only depth 0), so a horizontal story row or a comment sheet inside a post cannot hide the bar.
class DockScrollWatcher extends StatefulWidget {
  final Widget child;
  const DockScrollWatcher({super.key, required this.child});

  @override
  State<DockScrollWatcher> createState() => _DockScrollWatcherState();
}

class _DockScrollWatcherState extends State<DockScrollWatcher> {
  static const double threshold = 24;
  double _carry = 0;

  void _set(bool away) {
    if (dockScrolledAway.value != away) dockScrolledAway.value = away;
  }

  bool _onScroll(ScrollNotification n) {
    if (n.depth > 0) return false;
    if (n is ScrollStartNotification) {
      _carry = 0;
      return false;
    }
    if (n is! ScrollUpdateNotification) return false;
    if (n.metrics.pixels <= 0) {
      _carry = 0;
      _set(false);
      return false;
    }
    final d = n.scrollDelta ?? 0;
    if (d > 0 && !dockScrolledAway.value) {
      _carry += d;
      if (_carry >= threshold) {
        _carry = 0;
        _set(true);
      }
    } else if (d < 0 && dockScrolledAway.value) {
      _carry -= d;
      if (_carry >= threshold) {
        _carry = 0;
        _set(false);
      }
    }
    return false;
  }

  @override
  Widget build(BuildContext context) => NotificationListener<ScrollNotification>(
      onNotification: _onScroll, child: widget.child);
}

/// Slides the dock out of the way while [dockScrolledAway] is true, and back when it is false.
/// It stays in the tree (so its height and the tab layout never jump) and stops taking taps while
/// it is away.
class DockSlide extends StatefulWidget {
  final Widget child;
  final Duration duration;
  const DockSlide({super.key, required this.child, this.duration = const Duration(milliseconds: 220)});

  @override
  State<DockSlide> createState() => _DockSlideState();
}

class _DockSlideState extends State<DockSlide> {
  @override
  void initState() {
    super.initState();
    dockScrolledAway.addListener(_look);
  }

  @override
  void dispose() {
    dockScrolledAway.removeListener(_look);
    super.dispose();
  }

  void _look() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final away = dockScrolledAway.value;
    return AnimatedSlide(
      key: const Key('dock_slide'),
      offset: away ? const Offset(0, 1.4) : Offset.zero,
      duration: widget.duration,
      curve: Curves.easeOutCubic,
      child: AnimatedOpacity(
        opacity: away ? 0 : 1,
        duration: widget.duration,
        curve: Curves.easeOut,
        child: IgnorePointer(ignoring: away, child: widget.child),
      ),
    );
  }
}

/// Hides the shell dock while a photo, video or reels screen opened from a post fills the home
/// tab (see [homeFullScreen]); every other screen and the other tabs keep it.
class ShellDockGate extends StatefulWidget {
  final int activeIndex;
  final Widget child;
  const ShellDockGate({super.key, required this.activeIndex, required this.child});

  @override
  State<ShellDockGate> createState() => _ShellDockGateState();
}

class _ShellDockGateState extends State<ShellDockGate> {
  bool? _built;
  bool _queued = false;

  bool _compute() => homeFullScreen.value && mediaRouteOnScreen();

  void _look() {
    if (mounted) setState(() {});
  }

  /// The answer is worked out in build, never cached, and asked once more when the frame is done:
  /// a tab switch settles after the frame that built it, and a route pushed over a media screen
  /// turns its tickers off without changing homeFullScreen. Either way the old cached answer stayed
  /// wrong and the dock stayed drawn over the reel (device report, M71-O).
  void _recheck() {
    if (_queued) return;
    _queued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _queued = false;
      if (mounted && _compute() != _built) setState(() {});
    });
  }

  @override
  void initState() {
    super.initState();
    homeFullScreen.addListener(_look);
    dockRouteSignal.tick.addListener(_look);
  }

  @override
  void dispose() {
    homeFullScreen.removeListener(_look);
    dockRouteSignal.tick.removeListener(_look);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hide = _compute();
    _built = hide;
    _recheck();
    return hide ? const SizedBox.shrink() : widget.child;
  }
}

/// Reserves the floating dock's height at the bottom of every tab, so list
/// ends, CTAs and input rows are never under it. Collapses while a media route
/// fills the home tab, exactly when [ShellDockGate] hides the dock itself.
class ShellDockInset extends StatefulWidget {
  final Widget child;
  const ShellDockInset({super.key, required this.child});

  @override
  State<ShellDockInset> createState() => _ShellDockInsetState();
}

class _ShellDockInsetState extends State<ShellDockInset> {
  bool? _built;
  bool _queued = false;

  bool _compute() => !(homeFullScreen.value && mediaRouteOnScreen());

  void _look() {
    if (mounted) setState(() {});
  }

  /* same fresh answer and same after-the-frame recheck as ShellDockGate (M71-O) */
  void _recheck() {
    if (_queued) return;
    _queued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _queued = false;
      if (mounted && _compute() != _built) setState(() {});
    });
  }

  @override
  void initState() {
    super.initState();
    homeFullScreen.addListener(_look);
    dockRouteSignal.tick.addListener(_look);
  }

  @override
  void dispose() {
    homeFullScreen.removeListener(_look);
    dockRouteSignal.tick.removeListener(_look);
    super.dispose();
  }

  @override
  /* Edge to edge: the screen fills the whole display and the dock floats over it. Nothing is
     reserved under the dock; scroll views get the dock height as bottom padding (through the
     media query) so the last item can scroll up above it. */
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    /* asked fresh on every build, never cached (M71-O) */
    final shown = _compute();
    _built = shown;
    _recheck();
    final inset = shown ? RootDockOverlay.barHeight + mq.viewPadding.bottom : 0.0;
    return KeyedSubtree(
      key: const Key('shell_dock_inset'),
      child: MediaQuery(
        data: mq.copyWith(
            padding: mq.padding.copyWith(bottom: mq.padding.bottom > inset ? mq.padding.bottom : inset)),
        child: widget.child,
      ),
    );
  }
}

/// Floating glass bottom dock, matching the website's mobile floating dock
/// (alsrori.com _footer.bottom_bar.tpl): pill-shaped translucent bar with
/// blur, 64px tall, 14px above the safe area, active item in a dark circle,
/// red counters. Destinations stay the app's native tabs.
class FloatingDock extends StatelessWidget {
  final int activeIndex;
  final ValueChanged<DockItem> onSelect;
  final String? avatarUrl;
  final String messagesCounter;
  final String notificationsCounter;

  /// The avatar opens the person's own profile straight away; a long press opens the accounts
  /// sheet, where another account can be added. Both fall back to the settings tab.
  final VoidCallback? onAccountPress;
  final VoidCallback? onAccountLongPress;

  const FloatingDock({
    super.key,
    required this.activeIndex,
    required this.onSelect,
    required this.avatarUrl,
    required this.messagesCounter,
    required this.notificationsCounter,
    this.onAccountPress,
    this.onAccountLongPress,
  });

  @override
  Widget build(BuildContext context) {
    /* the bar's own surface and ink come from the theme: the dock is the one element on every
       screen, so a hand-written dark/light pair here was the most visible break in the light build */
    final scheme = Theme.of(context).colorScheme;
    final bg = scheme.surface.withValues(alpha: 0.9);
    final iconColor = scheme.onSurface;
    final activeBg = scheme.onSurface.withValues(alpha: 0.1);
    final borderColor = scheme.onSurface.withValues(alpha: 0.09);

    /* The live door in the bar itself, as a filled red button: an icon in a header was not found
       once already, so this one is the loudest thing on the bar and it says what it is. */
    Widget liveItem(bool isActive, VoidCallback onPress) => Expanded(
          child: Semantics(
            button: true,
            selected: isActive,
            label: tr('Live'),
            child: GestureDetector(
              key: const ValueKey('dock-live'),
              behavior: HitTestBehavior.opaque,
              onTap: onPress,
              child: Center(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: const Color(0xFFE0245E),
                    shape: BoxShape.circle,
                    boxShadow: isActive
                        ? [
                            BoxShadow(
                                color: const Color(0xFFE0245E).withValues(alpha: 0.45),
                                blurRadius: 10,
                                spreadRadius: 1)
                          ]
                        : null,
                  ),
                  child: const Icon(Icons.sensors, size: 22, color: Colors.white),
                ),
              ),
            ),
          ),
        );

    // key: stable id used by tests; selected: highlighted; onPress: action.
    Widget item(String key, bool isActive, VoidCallback onPress, Widget icon,
        Widget activeIcon,
        {String badge = "0", String? label, VoidCallback? onLongPress}) {
      final showBadge = badge != "0" && badge.isNotEmpty;
      return Expanded(
        child: Semantics(
          button: true,
          selected: isActive,
          label: label,
          child: GestureDetector(
            key: ValueKey('dock-$key'),
            behavior: HitTestBehavior.opaque,
            onTap: onPress,
            onLongPress: onLongPress,
            child: Center(
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: isActive ? activeBg : Colors.transparent,
                    ),
                    child: Center(
                      child: IconTheme(
                        data: IconThemeData(color: iconColor, size: 24),
                        child: isActive ? activeIcon : icon,
                      ),
                    ),
                  ),
                  if (showBadge)
                    Positioned(
                      top: 0,
                      right: 0,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 4, vertical: 1),
                        constraints:
                            const BoxConstraints(minWidth: 16, minHeight: 16),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEF4444),
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: Text(
                          badge,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                              fontSize: 10,
                              height: 1.1,
                              color: Colors.white,
                              fontWeight: FontWeight.bold),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    // Keyboard open: the bar steps aside so inputs are never covered.
    if (MediaQuery.viewInsetsOf(context).bottom > 0) {
      return const SizedBox.shrink();
    }

    return ValueListenableBuilder<String?>(
      valueListenable: homeSection,
      builder: (context, section, _) {
        final onHome = activeIndex == 0;
        Widget avatarIcon(bool active) => Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: iconColor, width: active ? 2 : 0),
                image: (avatarUrl != null && avatarUrl!.isNotEmpty)
                    ? DecorationImage(
                        image: NetworkImage(avatarUrl!), fit: BoxFit.cover)
                    : null,
              ),
              child: (avatarUrl == null || avatarUrl!.isEmpty)
                  ? Icon(Icons.person, size: 18, color: iconColor)
                  : null,
            );
        return _dockBar(context, bg, borderColor, [
          item('home', onHome && section == null, () => onSelect(DockItem.home),
              const Icon(Icons.home_outlined), const Icon(Icons.home),
              label: tr('Home')),
          item(
              'reels',
              onHome && section == 'reels',
              () => onSelect(DockItem.reels),
              const Icon(Icons.movie_filter_outlined),
              const Icon(Icons.movie_filter),
              label: tr('Reels')),
          item(
              'explore',
              onHome && section == 'explore',
              () => onSelect(DockItem.explore),
              const Icon(Icons.storefront_outlined),
              const Icon(Icons.storefront),
              label: tr('Explore')),
          liveItem(onHome && section == 'live', () => onSelect(DockItem.live)),
          item(
              'chats',
              activeIndex == 1,
              () => onSelect(DockItem.chats),
              const Icon(Icons.chat_bubble_outline),
              const Icon(Icons.chat_bubble),
              badge: messagesCounter,
              label: tr('Chats')),
          item(
              'notifications',
              activeIndex == 2,
              () => onSelect(DockItem.notifications),
              const Icon(Icons.notifications_outlined),
              const Icon(Icons.notifications),
              badge: notificationsCounter,
              label: tr('Notifications')),
          item('account', activeIndex == 4,
              onAccountPress ?? () => onSelect(DockItem.account),
              avatarIcon(false), avatarIcon(true),
              label: tr('Profile'), onLongPress: onAccountLongPress),
        ]);
      },
    );
  }

  Widget _dockBar(BuildContext context, Color bg, Color borderColor,
      List<Widget> children) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(9999),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
            child: Container(
              height: 64,
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(9999),
                border: Border.all(color: borderColor, width: 1),
                boxShadow: [
                  BoxShadow(
                      color: Colors.black.withValues(alpha: 0.12),
                      blurRadius: 36,
                      offset: const Offset(0, 16)),
                  BoxShadow(
                      color: Colors.black.withValues(alpha: 0.05),
                      blurRadius: 12,
                      offset: const Offset(0, 4)),
                ],
              ),
              child: Row(
                children: children,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
