import 'dart:math' as math;

import 'package:flutter/material.dart';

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
