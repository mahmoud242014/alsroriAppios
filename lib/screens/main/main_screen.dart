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
//import '../../providers/socket_provider.dart';
import '../../utilities/functions.dart';

@RoutePage()
class MainScreen extends ConsumerStatefulWidget {
  static const routeName = '/main';

  const MainScreen({super.key});

  @override
  ConsumerState<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends ConsumerState<MainScreen> {
  Timer? heartbeatTimer;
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

  // API Call: registerOneSignalId
  Future<void> registerOneSignalId() async {
    final $user = ref.read(userProvider);
    /* check if oneSignalId is already registered */
    if ($user.isEmpty || ($user['session_onesignal_user_id'] != null && $user['session_onesignal_user_id'].isNotEmpty)) {
      return;
    }
    /* get oneSignalId */
    final oneSignalId = await getOneSignalId();
    if (oneSignalId == null) {
      return;
    }
    /* register oneSignalId */
    final response = await sendAPIRequest(
      'user/onesignal',
      method: 'POST',
      body: {
        'onesignal_id': oneSignalId,
      },
    );
    if (response['statusCode'] == 200) {
      ref.read(userProvider.notifier).update('session_onesignal_user_id', oneSignalId);
    }
  }

  // Heartbeat: initHeartbeat
  void initHeartbeat() {
    final $system = ref.read(systemProvider);
    final heartbeatMinutes = ($system['chat_heartbeat'] != null) ? int.parse($system['chat_heartbeat']) : 5;
    heartbeatTimer = Timer.periodic(Duration(seconds: heartbeatMinutes), (timer) async {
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
    registerOneSignalId();
    //_initSocket();
  }

  @override
  void dispose() {
    heartbeatTimer?.cancel();
    super.dispose();
    // if (socket != null) {
    //   socket.disconnect();
    // }
  }

  @override
  Widget build(BuildContext context) {
    final $user = ref.watch(userProvider);
    return AutoTabsScaffold(
      extendBody: true,
      routes: [
        FeedRoute(),
        ChatsRoute(),
        NotificationsRoute(),
        ContactsRouter(),
        SettingsRouter(),
      ],
      bottomNavigationBuilder: (_, tabsRouter) {
        final currentIndex = tabsRouter.activeIndex;
        // Check if the user is leaving the chats tab
        if (_previousIndex == 1 && currentIndex != 1) {
          if (int.parse($user['user_live_messages_counter']) > 0) {
            resetChatsCounter();
            WidgetsBinding.instance.addPostFrameCallback((_) {
              ref.read(userProvider.notifier).update('user_live_messages_counter', "0");
            });
          }
        }
        // Check if the user is leaving the calls tab
        if (audioVideoCallEnabled) {
          if (_previousIndex == 1 && currentIndex != 1) {
            if (int.parse($user['user_live_calls_counter']) > 0) {
              resetCallsCounter();
              WidgetsBinding.instance.addPostFrameCallback((_) {
                ref.read(userProvider.notifier).update('user_live_calls_counter', "0");
              });
            }
          }
        }
        // Update previous index for next time
        _previousIndex = currentIndex;
        return _FloatingDock(
          activeIndex: tabsRouter.activeIndex,
          onTap: tabsRouter.setActiveIndex,
          messagesCounter: ($user.isNotEmpty && $user['user_live_messages_counter'] != null) ? $user['user_live_messages_counter'].toString() : "0",
          notificationsCounter: ($user.isNotEmpty && $user['user_live_notifications_counter'] != null) ? $user['user_live_notifications_counter'].toString() : "0",
        );
      },
    );
  }
}

/// Floating glass bottom dock, matching the website's mobile floating dock
/// (alsrori.com _footer.bottom_bar.tpl): pill-shaped translucent bar with
/// blur, 64px tall, 14px above the safe area, active item in a dark circle,
/// red counters. Destinations stay the app's native tabs.
class _FloatingDock extends StatelessWidget {
  final int activeIndex;
  final ValueChanged<int> onTap;
  final String messagesCounter;
  final String notificationsCounter;

  const _FloatingDock({
    required this.activeIndex,
    required this.onTap,
    required this.messagesCounter,
    required this.notificationsCounter,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark
        ? const Color(0xFF1C1E21).withValues(alpha: 0.9)
        : Colors.white.withValues(alpha: 0.9);
    final iconColor = isDark ? const Color(0xFFE4E6EB) : const Color(0xFF111827);
    final activeBg = isDark ? Colors.white.withValues(alpha: 0.12) : Colors.black.withValues(alpha: 0.08);
    final borderColor = isDark ? Colors.white.withValues(alpha: 0.1) : Colors.black.withValues(alpha: 0.08);

    Widget item(int index, Widget icon, Widget activeIcon, {String badge = "0"}) {
      final isActive = activeIndex == index;
      final showBadge = badge != "0" && badge.isNotEmpty;
      return Expanded(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => onTap(index),
          child: Center(
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  width: 46,
                  height: 46,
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
                    top: 2,
                    right: 2,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                      constraints: const BoxConstraints(minWidth: 17, minHeight: 17),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEF4444),
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: Text(
                        badge,
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 10, height: 1.1, color: Colors.white, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    }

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
                  BoxShadow(color: Colors.black.withValues(alpha: 0.12), blurRadius: 36, offset: const Offset(0, 16)),
                  BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 12, offset: const Offset(0, 4)),
                ],
              ),
              child: Row(
                children: [
                  item(0, const Icon(Icons.home_outlined), const Icon(Icons.home)),
                  item(1, const Icon(Icons.chat_bubble_outline), const Icon(Icons.chat_bubble), badge: messagesCounter),
                  item(2, const Icon(Icons.notifications_outlined), const Icon(Icons.notifications), badge: notificationsCounter),
                  item(3, const Icon(Icons.people_outline), const Icon(Icons.people)),
                  item(4, const Icon(Icons.tune), const Icon(Icons.tune)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
