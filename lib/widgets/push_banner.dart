import 'dart:async';

import 'package:flutter/material.dart';

import '../common/themes.dart';
import '../utilities/push/push_service.dart';
import 'brand_logo.dart';

/// Carries a push that arrived while the app is open to the banner host.
///
/// A stream rather than a notifier: two notifications can carry the same text
/// and each one still has to show.
class PushBanners {
  PushBanners._();

  static final StreamController<PushMessage> _controller =
      StreamController<PushMessage>.broadcast();

  static Stream<PushMessage> get stream => _controller.stream;

  static void show(PushMessage message) {
    if (message.isEmpty || _controller.isClosed) return;
    _controller.add(message);
  }
}

/// The banner itself: the app's own notification, drawn in the app's language
/// and colours instead of the OS copy.
class PushBanner extends StatelessWidget {
  final PushMessage message;
  final VoidCallback? onTap;

  const PushBanner({super.key, required this.message, this.onTap});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
      child: Material(
        color: isDark ? xSurfaceDark : xBackgroundColor,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: isDark ? xBorderColorDark : xBorderColor,
                width: 0.8,
              ),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x33000000),
                  blurRadius: 14,
                  offset: Offset(0, 4),
                ),
              ],
            ),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(9),
                  child: Container(
                    color: isDark ? xBackgroundColorDark : xBorderColor,
                    padding: const EdgeInsets.all(4),
                    child: const BrandLogo(height: 22),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (message.title.trim().isNotEmpty)
                        Text(
                          message.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: isDark ? xTextColorDark : xTextColor,
                          ),
                        ),
                      if (message.body.trim().isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          message.body,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.25,
                            color: (isDark ? xTextColorDark : xTextColor)
                                .withValues(alpha: 0.78),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Sits above the app and slides a [PushBanner] in from the top whenever a push
/// arrives while the app is open. It leaves on its own, and a tap opens what the
/// notification is about.
class PushBannerHost extends StatefulWidget {
  final Widget child;

  /// Called when the banner is tapped, before it closes.
  final void Function(PushMessage message)? onTap;

  /// How long the banner stays. Kept short on purpose: it is a glance, not a
  /// screen.
  final Duration visible;

  const PushBannerHost({
    super.key,
    required this.child,
    this.onTap,
    this.visible = const Duration(seconds: 5),
  });

  @override
  State<PushBannerHost> createState() => _PushBannerHostState();
}

class _PushBannerHostState extends State<PushBannerHost> {
  StreamSubscription<PushMessage>? _sub;
  Timer? _hideTimer;
  PushMessage? _message;
  bool _shown = false;

  @override
  void initState() {
    super.initState();
    _sub = PushBanners.stream.listen(_present);
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _sub?.cancel();
    super.dispose();
  }

  void _present(PushMessage message) {
    if (!mounted) return;
    _hideTimer?.cancel();
    setState(() {
      _message = message;
      _shown = true;
    });
    _hideTimer = Timer(widget.visible, _hide);
  }

  void _hide() {
    if (!mounted) return;
    setState(() => _shown = false);
    _hideTimer = Timer(const Duration(milliseconds: 220), () {
      if (!mounted) return;
      setState(() => _message = null);
    });
  }

  void _tap() {
    final message = _message;
    _hideTimer?.cancel();
    if (message != null) widget.onTap?.call(message);
    _hide();
  }

  @override
  Widget build(BuildContext context) {
    final message = _message;
    final top = MediaQuery.maybeOf(context)?.padding.top ?? 0;
    return Stack(
      children: [
        widget.child,
        if (message != null)
          Positioned(
            top: top + 2,
            left: 0,
            right: 0,
            child: IgnorePointer(
              ignoring: !_shown,
              child: AnimatedSlide(
                offset: _shown ? Offset.zero : const Offset(0, -1.4),
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                child: AnimatedOpacity(
                  opacity: _shown ? 1 : 0,
                  duration: const Duration(milliseconds: 180),
                  child: PushBanner(message: message, onTap: _tap),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
