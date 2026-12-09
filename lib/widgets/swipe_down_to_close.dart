import 'package:flutter/gestures.dart' show VelocityTracker, PointerDeviceKind;
import 'package:flutter/material.dart';

/// Pull a full-screen viewer down to close it, the way the social apps do.
///
/// One rule: the content follows the finger downward, the background dims as it moves, and letting
/// go past [threshold] (or with enough speed) closes the screen. Anything less springs back, so a
/// half-hearted swipe never closes something the person wanted to look at.
///
/// The pointer is tracked with a [Listener] rather than a gesture recognizer on purpose: a viewer
/// is built on a pager or a zoomable image, and those already own the drag gestures. A listener
/// sees the movement without joining that fight, and [enabled] keeps it out of the way entirely
/// while the thing underneath is busy (a zoomed photo, a pager that is not on its first page).
class SwipeDownToClose extends StatefulWidget {
  const SwipeDownToClose({
    super.key,
    required this.child,
    this.enabled,
    this.onClose,
    this.onEngage,
    this.threshold = 110,
    this.background = Colors.black,
  });

  final Widget child;

  /// Whether a pull may start right now. Null means always.
  final bool Function()? enabled;

  /// What closing means. Null pops the route.
  final VoidCallback? onClose;

  /// Told when the pull starts and stops, so a pager underneath can stop scrolling for the
  /// duration of the gesture.
  final void Function(bool pulling)? onEngage;

  /// How far down the content has to travel before letting go closes it.
  final double threshold;

  /// What the screen fades toward as the content moves.
  final Color background;

  @override
  State<SwipeDownToClose> createState() => _SwipeDownToCloseState();
}

class _SwipeDownToCloseState extends State<SwipeDownToClose>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spring;

  @override
  void initState() {
    super.initState();
    _spring = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 180))
      ..addListener(() {
        if (!mounted) return;
        setState(() => _dy = _from * (1 - _spring.value));
      });
  }

  double _dy = 0;
  double _from = 0;
  bool _pulling = false;
  double _startY = 0;
  double _startX = 0;

  /// Real finger speed, so a flick closes and a slow drag is judged on distance alone.
  final VelocityTracker _velocity = VelocityTracker.withKind(PointerDeviceKind.touch);

  bool get _mayPull => widget.enabled?.call() ?? true;

  @override
  void dispose() {
    _spring.dispose();
    super.dispose();
  }

  void _down(PointerDownEvent e) {
    if (!_mayPull) return;
    _spring.stop();
    _startY = e.position.dy;
    _startX = e.position.dx;
    _velocity.addPosition(e.timeStamp, e.position);
    if (_dy > 0) {
      /* a new touch while the content is still displaced keeps it there */
      setState(() => _from = _dy);
    }
  }

  void _move(PointerMoveEvent e) {
    if (!_mayPull) return;
    _velocity.addPosition(e.timeStamp, e.position);
    final dy = e.position.dy - _startY;
    final dx = (e.position.dx - _startX).abs();
    if (!_pulling) {
      /* a downward pull, not a sideways page turn and not a tap */
      if (dy < 10 || dx > dy) return;
      _pulling = true;
      widget.onEngage?.call(true);
    }
    setState(() => _dy = dy < 0 ? 0 : dy);
  }

  void _up(PointerUpEvent e) {
    if (!_pulling) {
      if (_dy > 0) _back();
      return;
    }
    final speed = _velocity.getVelocity().pixelsPerSecond.dy; /* pixels per second, downward */
    _pulling = false;
    widget.onEngage?.call(false);
    /* a flick only counts once the content has actually travelled: a tiny fast twitch on a photo
       must not throw the viewer away */
    final flicked = speed > 1200 && _dy > 60;
    if (_dy > widget.threshold || flicked) {
      if (widget.onClose != null) {
        widget.onClose!();
      } else {
        Navigator.of(context).maybePop();
      }
      return;
    }
    _back();
  }

  void _back() {
    _from = _dy;
    _spring.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final moved = _dy > 0;
    final faded = (1 - _dy / 700).clamp(0.35, 1.0);
    final scale = (1 - _dy / 2400).clamp(0.88, 1.0);
    return Listener(
      onPointerDown: _down,
      onPointerMove: _move,
      onPointerUp: _up,
      onPointerCancel: (_) {
        if (_pulling) {
          _pulling = false;
          widget.onEngage?.call(false);
        }
        if (_dy > 0) _back();
      },
      child: moved
          ? Stack(fit: StackFit.expand, children: [
              ColoredBox(
                  color: widget.background
                      .withValues(alpha: (1 - _dy / 500).clamp(0.25, 1.0))),
              Transform.translate(
                offset: Offset(0, _dy),
                child: Transform.scale(
                  scale: scale,
                  child: Opacity(opacity: faded, child: widget.child),
                ),
              ),
            ])
          : widget.child,
    );
  }
}
