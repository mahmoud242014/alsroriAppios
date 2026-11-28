import 'package:flutter/material.dart';
import '../screens/main/main_screen.dart';

/// Shows the floating bottom bar over screens that live above the shell
/// (chat conversation, story viewer) and reserves its height, so message
/// inputs and media controls are never covered. Hidden while the keyboard is
/// open.
class RootDockOverlay extends StatelessWidget {
  final Listenable listenable;
  final bool Function() showOn;
  final Map user;
  /// Which bar item is current for the screen on top (null = the shell's tab).
  final int? Function()? activeIndex;
  final Widget child;
  const RootDockOverlay({super.key, required this.listenable, required this.showOn, required this.user, required this.child, this.activeIndex});

  static const double barHeight = 78; // 64 bar + 14 gap

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: listenable,
      builder: (context, _) {
        final show = showOn();
        final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
        if (!show) return child;
        final safe = MediaQuery.paddingOf(context).bottom;
        final reserve = keyboard ? 0.0 : barHeight + safe;
        String c(String k) => (user.isNotEmpty && user[k] != null) ? user[k].toString() : '0';
        return Stack(children: [
          // Same surface as the app's screens, so nothing black shows under the reserved strip.
          Positioned.fill(child: ColoredBox(color: Theme.of(context).scaffoldBackgroundColor)),
          Positioned.fill(bottom: reserve, child: MediaQuery.removePadding(context: context, removeBottom: !keyboard, child: child)),
          if (!keyboard)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Material(
                type: MaterialType.transparency,
                child: FloatingDock(
                  activeIndex: activeIndex?.call() ?? shellTabs?.activeIndex ?? 0,
                  avatarUrl: (user.isNotEmpty && user['user_picture'] != null) ? user['user_picture'].toString() : null,
                  onSelect: dockSelect,
                  messagesCounter: c('user_live_messages_counter'),
                  notificationsCounter: c('user_live_notifications_counter'),
                ),
              ),
            ),
        ]);
      },
    );
  }
}
