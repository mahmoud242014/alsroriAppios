import 'dart:math' as math;

import 'package:flutter/material.dart';

/// The love reaction, built from the same recipe as the like sphere.
///
/// One continuous body: a radial ramp from a light point at 34% across and 24% down, pale blue
/// through periwinkle and violet to magenta, then a deep tone that gathers at the edge and at the
/// point. A white gloss sits over the top half, a soft sheen and a small glint on the lit lobe, a
/// faint bounce low right, and the lower third drops deep. There is no outline and no facet: the
/// volume comes from the ramp, the way it does on the sphere.
///
/// The shape is a heart with a crisp cleft and two round lobes, and the point stays sharp, because
/// at 18 px the silhouette is all that is left. Motion is the sphere's slow pulse plus a gloss
/// sweep, and both stop when the platform asks for reduced motion.
class GlassHeart extends StatefulWidget {
  const GlassHeart({
    super.key,
    this.size = 22,
    this.play = true,
    this.reducedMotion,
  });

  final double size;
  final bool play;
  final bool? reducedMotion;

  @override
  State<GlassHeart> createState() => _GlassHeartState();
}

class _GlassHeartState extends State<GlassHeart>
    with SingleTickerProviderStateMixin {
  AnimationController? _c;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = widget.reducedMotion ??
        WidgetsBinding.instance.platformDispatcher.accessibilityFeatures
            .disableAnimations;
    if (reduced && _c != null) {
      _c!.dispose();
      _c = null;
    } else if (!reduced && widget.play && _c == null) {
      _c = AnimationController(vsync: this, duration: const Duration(seconds: 4))
        ..repeat();
    }
  }

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final painter = _GlassHeartPainter(_c);
    if (_c == null) {
      return CustomPaint(
        size: Size(widget.size, widget.size),
        painter: painter..still = true,
      );
    }
    return AnimatedBuilder(
      animation: _c!,
      builder: (_, __) => CustomPaint(
        size: Size(widget.size, widget.size),
        painter: painter..t = _c!.value,
      ),
    );
  }
}

/// The heart outline in unit coordinates, from the point up the left side, over the left lobe,
/// through the cleft and back down the right.
Path heartPath(Size s) {
  double x(double u) => u * s.width;
  double y(double v) => v * s.height;
  return Path()
    ..moveTo(x(0.5), y(0.945))
    ..cubicTo(x(0.11), y(0.67), x(0.02), y(0.46), x(0.06), y(0.29))
    ..cubicTo(x(0.11), y(0.06), x(0.33), y(0.01), x(0.5), y(0.30))
    ..cubicTo(x(0.67), y(0.01), x(0.89), y(0.06), x(0.94), y(0.29))
    ..cubicTo(x(0.98), y(0.46), x(0.89), y(0.67), x(0.5), y(0.945))
    ..close();
}

/// Pale blue at the light point, periwinkle, violet, magenta, and the deep tone at the edge.
const List<Color> heartRamp = [
  Color(0xFF9FD8FF),
  Color(0xFF6A9BFF),
  Color(0xFF8A5CF5),
  Color(0xFFDA3FB8),
  Color(0xFF3A0C4A),
];

class _GlassHeartPainter extends CustomPainter {
  _GlassHeartPainter(this.c) : super(repaint: c);

  final AnimationController? c;
  double t = 0;
  bool still = false;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final path = heartPath(size);
    canvas.save();
    canvas.clipPath(path);

    /* the body: one radial ramp from the light point, its deepest tone at the edge */
    final centre = Offset(size.width * 0.34, size.height * 0.24);
    final radius = size.width * 0.86;
    final body = Paint()
      ..shader = RadialGradient(
        center: Alignment(centre.dx / size.width * 2 - 1,
            centre.dy / size.height * 2 - 1),
        radius: radius / size.width,
        colors: heartRamp,
        stops: const [0.0, 0.25, 0.50, 0.75, 1.0],
      ).createShader(rect);
    canvas.drawRect(rect, body);

    /* the edge gathers the deep tone, the way the sphere's rim does */
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          center: Alignment(centre.dx / size.width * 2 - 1,
              centre.dy / size.height * 2 - 1),
          radius: radius / size.width,
          colors: const [Color(0x00180A2E), Color(0x00180A2E), Color(0x8C180A2E)],
          stops: const [0.0, 0.72, 1.0],
        ).createShader(rect),
    );

    /* the lower third goes deep, so the stone has weight */
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: const [Color(0x00000000), Color(0x00000000), Color(0x9E1A0620)],
          stops: const [0.0, 0.42, 1.0],
        ).createShader(rect),
    );

    /* gloss over the top half, swept slowly across the stone */
    final sweep = still ? 0.0 : math.sin(t * 2 * math.pi) * 0.12;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment(-1 + sweep, -1),
          end: Alignment(-0.4 + sweep, 0.25),
          colors: const [Color(0x55FFFFFF), Color(0x00FFFFFF)],
        ).createShader(rect),
    );

    /* the sheen and the glint on the lit lobe, and a faint bounce low right */
    _spot(canvas, size, const Offset(0.33, 0.24), 0.20, 0.55, Colors.white);
    _spot(canvas, size, const Offset(0.31, 0.22), 0.075, 0.92, Colors.white);
    _spot(canvas, size, const Offset(0.65, 0.58), 0.13, 0.16, Colors.white);

    canvas.restore();
  }

  void _spot(Canvas canvas, Size size, Offset at, double spread, double alpha,
      Color colour) {
    final r = size.width * spread;
    final centre = Offset(at.dx * size.width, at.dy * size.height);
    canvas.drawCircle(
      centre,
      r,
      Paint()
        ..shader = RadialGradient(
          colors: [colour.withValues(alpha: alpha), colour.withValues(alpha: 0)],
          stops: const [0.0, 1.0],
        ).createShader(Rect.fromCircle(center: centre, radius: r)),
    );
  }

  @override
  bool shouldRepaint(covariant _GlassHeartPainter old) =>
      old.t != t || old.still != still;
}
