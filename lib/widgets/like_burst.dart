import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// The double-tap burst, with the site's own numbers.
///
/// Copied from the site's reaction system rather than invented, because he judges this by
/// eye and a different curve reads as a different animation:
/// - 850 ms, cubic-bezier(0.175, 0.885, 0.32, 1.275);
/// - scale 0 -> 1.35 -> 1.05, then it rises 65 px and fades;
/// - a second double-tap (un-react) draws the same burst desaturated, grayscale(.9)
///   opacity(.7), with no shine;
/// - 120 px on a post, 130 px on a reel, and the reel burst carries six small hearts at
///   38 px that float up with it.
class LikeBurst extends StatefulWidget {
  const LikeBurst({
    super.key,
    required this.size,
    this.reacting = true,
    this.miniHearts = 0,
    this.icon,
  });

  /// 120 on a post, 130 on a reel.
  final double size;

  /// True when this burst means "liked". False draws the desaturated un-react burst.
  final bool reacting;

  /// Six on a reel, none on a post.
  final int miniHearts;

  /// The reaction face itself, already sized. Null draws nothing but the hearts.
  final Widget? icon;

  @override
  State<LikeBurst> createState() => _LikeBurstState();
}

class _LikeBurstState extends State<LikeBurst> with SingleTickerProviderStateMixin {
  static const Duration _burst = Duration(milliseconds: 850);
  static const Cubic _curve = Cubic(0.175, 0.885, 0.32, 1.275);
  static const double _rise = 65;

  late final AnimationController _c = AnimationController(vsync: this, duration: _burst);

  @override
  void initState() {
    super.initState();
    _c.forward(from: 0);
  }

  @override
  void didUpdateWidget(covariant LikeBurst old) {
    super.didUpdateWidget(old);
    if (old.reacting != widget.reacting) _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  /// 0 -> 1.35 on the site's curve, then back to 1.05, then it holds while the rise runs.
  double _scale(double t) {
    if (t <= 0.55) return _curve.transform((t / 0.55).clamp(0.0, 1.0)) * 1.35;
    if (t <= 0.70) {
      final k = (t - 0.55) / 0.15;
      return 1.35 - 0.30 * Curves.easeOut.transform(k);
    }
    return 1.05;
  }

  /// The rise and the fade only start once the pop has settled, as on the site.
  double _lift(double t) => t <= 0.70 ? 0 : _rise * Curves.easeIn.transform((t - 0.70) / 0.30);

  double _fade(double t) {
    if (t <= 0.70) return 1;
    final k = (t - 0.70) / 0.30;
    return (1 - k).clamp(0.0, 1.0) * (widget.reacting ? 1 : 0.7);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final t = _c.value;
        final content = Transform.translate(
          offset: Offset(0, -_lift(t)),
          child: Transform.scale(
            scale: _scale(t),
            child: Opacity(
              opacity: _fade(t),
              child: widget.reacting
                  ? widget.icon
                  : ColorFiltered(
                      /* the un-react burst is the same drawing desaturated */
                      colorFilter: const ColorFilter.matrix(<double>[
                        0.2126, 0.7152, 0.0722, 0, 0, //
                        0.2126, 0.7152, 0.0722, 0, 0, //
                        0.2126, 0.7152, 0.0722, 0, 0, //
                        0, 0, 0, 0.9, 0,
                      ]),
                      child: widget.icon,
                    ),
            ),
          ),
        );
        if (widget.miniHearts <= 0) return content;
        return Stack(
          alignment: Alignment.center,
          clipBehavior: Clip.none,
          children: [
            content,
            for (var i = 0; i < widget.miniHearts; i++) _heart(i, t),
          ],
        );
      },
    );
  }

  /// Six hearts at 38 px, fanned out and rising a little behind the mark.
  Widget _heart(int i, double t) {
    final spread = (i - (widget.miniHearts - 1) / 2) * 34.0;
    final delay = 0.06 * i;
    final local = ((t - delay) / (1 - delay)).clamp(0.0, 1.0);
    final rise = -(_rise * 1.4) * Curves.easeOut.transform(local);
    final opacity = (1 - local).clamp(0.0, 1.0);
    return Transform.translate(
      offset: Offset(spread * Curves.easeOut.transform(local), rise),
      child: Opacity(
        opacity: opacity,
        child: Transform.rotate(
          angle: math.pi / 18 * (i.isEven ? 1 : -1),
          child: Icon(Icons.favorite, size: 38, color: Colors.pinkAccent.withValues(alpha: 0.9)),
        ),
      ),
    );
  }
}

/// Where a burst should start when a widget was just tapped: the middle of that widget.
///
/// Null when the widget has not been laid out yet, which the caller treats as "no burst".
Offset? burstPointFrom(BuildContext context) {
  final box = context.findRenderObject();
  if (box is! RenderBox || !box.hasSize) return null;
  return box.localToGlobal(box.size.center(Offset.zero));
}

/// Shows the burst once, starting where the touch happened, above everything else on the screen.
///
/// The mark used to be centred in the media box, so a reaction pressed at the right edge of a reel
/// drew its thumb in the middle of the picture - the defect the client photographed. Drawing it on
/// the overlay at the touched point makes one call correct for a double tap on a photo, a double tap
/// on a reel and the reaction button itself, and no surrounding layout can move it.
void showLikeBurst(
  BuildContext context,
  Offset? at, {
  double size = 120,
  bool reacting = true,
  int miniHearts = 0,
  Widget? icon,
}) {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  final screen = MediaQuery.sizeOf(context);
  final origin = at ?? Offset(screen.width / 2, screen.height / 2);
  /* a light tap under the finger that started it, in step with the first frame of the pop */
  HapticFeedback.lightImpact();
  late OverlayEntry entry;
  var removed = false;
  void done() {
    if (removed) return;
    removed = true;
    if (entry.mounted) entry.remove();
  }

  entry = OverlayEntry(
    builder: (_) => _BurstAt(
      at: origin,
      size: size,
      reacting: reacting,
      miniHearts: miniHearts,
      icon: icon,
      onDone: done,
    ),
  );
  overlay.insert(entry);
}

/// The burst, pinned to a point on the screen and taken away when it has finished.
class _BurstAt extends StatefulWidget {
  const _BurstAt({
    required this.at,
    required this.size,
    required this.reacting,
    required this.miniHearts,
    required this.icon,
    required this.onDone,
  });

  final Offset at;
  final double size;
  final bool reacting;
  final int miniHearts;
  final Widget? icon;
  final VoidCallback onDone;

  @override
  State<_BurstAt> createState() => _BurstAtState();
}

class _BurstAtState extends State<_BurstAt> {
  static const Duration _life = Duration(milliseconds: 900);

  @override
  void initState() {
    super.initState();
    Future<void>.delayed(_life, () {
      if (mounted) widget.onDone();
    });
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final screen = media.size;
    final w = widget.size;
    final minLeft = 6.0;
    final maxLeft = math.max(minLeft, screen.width - w - 6);
    final minTop = media.padding.top + 6;
    final maxTop = math.max(minTop, screen.height - w - 6);
    return Positioned(
      left: (widget.at.dx - w / 2).clamp(minLeft, maxLeft),
      top: (widget.at.dy - w / 2).clamp(minTop, maxTop),
      width: w,
      height: w,
      child: IgnorePointer(
        child: LikeBurst(
          key: const Key('like_burst_overlay'),
          size: w,
          reacting: widget.reacting,
          miniHearts: widget.miniHearts,
          icon: widget.icon,
        ),
      ),
    );
  }
}
