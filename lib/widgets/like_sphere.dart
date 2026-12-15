import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// The site's like mark: the sphere the site serves, with the site's own pop and shine.
///
/// The drawing is not a redrawing. `assets/images/icons/alsrori-like-sphere.svg` is the file the site
/// serves at `content/themes/default/images/alsrori-like-sphere.svg` (sha256 e6510e23…), copied in
/// unchanged, so the app and the site cannot drift into two different marks. What this widget adds is
/// the motion, and it is the site's motion, not a close approximation of it: a 420 ms pop on
/// cubic-bezier(.2, 1.5, .4, 1) around 50% 60%, then a 620 ms shine that starts 60 ms later and
/// carries a 115° white band across the sphere and fades it out.
///
/// Reduced motion keeps the mark and drops both animations, which is what the site's
/// `prefers-reduced-motion` block does.
class LikeSphere extends StatefulWidget {
  const LikeSphere({
    super.key,
    this.size = 22,
    this.play = false,
    this.reducedMotion,
  });

  /// 22 in the reaction button, 30 in the picker, the two sizes the site uses.
  final double size;

  /// True to play the pop and the shine once, when the mark appears. A static mark is just [play]
  /// false, so a caller that only wants the artwork never starts a clock.
  final bool play;

  /// Overrides the platform's reduced-motion setting. Left null, the widget reads it, which is what
  /// production does.
  final bool? reducedMotion;

  @override
  State<LikeSphere> createState() => _LikeSphereState();
}

/// The site's pop, frame by frame: scale and rotation at [t], the animation's raw progress.
///
/// In CSS the timing function applies to each keyframe interval, not to the animation as a whole, so
/// the curve runs twice here: once across 0%..55% and again across 55%..100%. Running it once across
/// the whole 420 ms is a different animation, and it is wrong in a way you can see: the curve
/// overshoots past 1, which on the whole-animation reading pushes the mark back down through 1.0 in
/// the middle of the pop.
({double scale, double angle}) likePopAt(double t) {
  final raw = t.clamp(0.0, 1.0);
  if (raw <= 0.55) {
    final e = likePopCurve.transform(raw / 0.55);
    return (scale: 0.7 + (1.18 - 0.7) * e, angle: -9 + (4 - (-9)) * e);
  }
  final e = likePopCurve.transform((raw - 0.55) / 0.45);
  return (scale: 1.18 + (1.0 - 1.18) * e, angle: 4 + (0 - 4) * e);
}

/// cubic-bezier(.2, 1.5, .4, 1), the site's own curve, overshoot and all.
const Cubic likePopCurve = Cubic(0.2, 1.5, 0.4, 1);

/// The site's shine at [t], the animation's raw progress.
///
/// Two things move at once and they are not the same movement. The band travels from 175% to -75% on
/// `ease-out` across the whole 620ms; its visibility has its own keyframes, nothing at the start, full
/// at 15%, gone at the end. CSS eases each keyframe interval separately, which is what this does.
({double travel, double opacity}) likeShineAt(double t) {
  final raw = t.clamp(0.0, 1.0);
  final travel = Curves.easeOut.transform(raw);
  final opacity = raw < 0.15
      ? Curves.easeOut.transform(raw / 0.15)
      : 1 - Curves.easeOut.transform((raw - 0.15) / 0.85);
  return (travel: travel, opacity: opacity.clamp(0.0, 1.0));
}

/// How visible the band is at [t], 0 to 1. Nothing at the ends, full at 15%.
double likeShineOpacityAt(double t) => likeShineAt(t).opacity;

class _LikeSphereState extends State<LikeSphere> with TickerProviderStateMixin {
  static const Duration _pop = Duration(milliseconds: 420);
  static const Duration _shine = Duration(milliseconds: 620);
  static const Duration _shineDelay = Duration(milliseconds: 60);

  late final AnimationController _popController =
      AnimationController(vsync: this, duration: _pop);
  late final AnimationController _shineController =
      AnimationController(vsync: this, duration: _shine);

  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started || !widget.play) return;
    final reduced =
        widget.reducedMotion ?? MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduced) return;
    _started = true;
    _popController.forward(from: 0);
    Future<void>.delayed(_shineDelay, () {
      if (mounted) _shineController.forward(from: 0);
    });
  }

  @override
  void dispose() {
    _popController.dispose();
    _shineController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mark = SizedBox(
      width: widget.size,
      height: widget.size,
      child: Stack(fit: StackFit.expand, children: [
        SvgPicture.asset(
          'assets/images/icons/alsrori-like-sphere.svg',
          width: widget.size,
          height: widget.size,
        ),
        AnimatedBuilder(
          animation: _shineController,
          builder: (_, __) {
            final at = likeShineAt(_shineController.value);
            return IgnorePointer(
              child: CustomPaint(
                painter: _LikeShinePainter(at.travel, at.opacity),
              ),
            );
          },
        ),
      ]),
    );
    if (!widget.play) return mark;
    return AnimatedBuilder(
      animation: _popController,
      builder: (_, child) {
        final at = likePopAt(_popController.value);
        return Transform.rotate(
          angle: at.angle * math.pi / 180,
          alignment: const Alignment(0, 0.2),
          child: Transform.scale(
            scale: at.scale,
            alignment: const Alignment(0, 0.2),
            child: child,
          ),
        );
      },
      child: mark,
    );
  }
}

/// A 115° white band travelling across the sphere, clipped to the sphere's circle so it can never
/// paint outside the mark.
class _LikeShinePainter extends CustomPainter {
  _LikeShinePainter(this.travel, this.opacity);

  /// Where the band is, 0 at the start of its run and 1 at the end.
  final double travel;

  /// How visible it is at that moment.
  final double opacity;

  @override
  void paint(Canvas canvas, Size size) {
    if (opacity <= 0) return;
    final centre = size.center(Offset.zero);
    final radius = size.shortestSide / 2;
    canvas.save();
    canvas.clipPath(Path()..addOval(Rect.fromCircle(center: centre, radius: radius)));
    canvas.translate(centre.dx, centre.dy);
    canvas.rotate(115 * math.pi / 180);
    final band = size.width * 0.42;
    final x = size.width * (1.75 - 2.5 * travel);
    final rect = Rect.fromLTWH(x - band, -size.height, band * 2, size.height * 2);
    final paint = Paint()
      ..shader = LinearGradient(
        colors: [
          const Color(0x00FFFFFF),
          Color.fromRGBO(255, 255, 255, 0.85 * opacity),
          const Color(0x00FFFFFF),
        ],
        stops: const [0, 0.5, 1],
      ).createShader(rect);
    canvas.drawRect(rect, paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_LikeShinePainter old) =>
      old.travel != travel || old.opacity != opacity;
}
