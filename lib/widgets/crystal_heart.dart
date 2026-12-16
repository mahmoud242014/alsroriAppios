import 'dart:math' as math;

import 'package:flutter/material.dart';

/// The crystal heart a verified member's love wears, drawn the way a gem is cut.
///
/// Large flat facets, about a dozen, meeting at sharp edges that radiate from the top cleft and fan
/// out to the rim. One continuous gradient runs across the whole stone, so each facet carries its
/// own slice of it: ice and pale blue upper left, periwinkle and violet through the middle, magenta
/// and red on the right, plum at the point. Light comes from the upper left: one bright specular on
/// that lobe, a smaller bounce low right, and a soft glow where light passes through.
///
/// There is no outline. The silhouette is the facets; the only bright lines are the edges between
/// two facets, which is what makes it read as cut glass instead of a sticker.
///
/// The motion is the pulse and the gloss sweep, unchanged. At 18 px the facet count is what keeps it
/// legible, so the cut stays coarse on purpose.
class CrystalHeart extends StatefulWidget {
  const CrystalHeart({
    super.key,
    this.size = 22,
    this.play = true,
    this.reducedMotion,
  });

  final double size;
  final bool play;
  final bool? reducedMotion;

  @override
  State<CrystalHeart> createState() => _CrystalHeartState();
}

class _CrystalHeartState extends State<CrystalHeart>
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
    final painter = CrystalPainter(heart: true, clock: _c);
    if (_c == null) {
      return CustomPaint(
          size: Size(widget.size, widget.size), painter: painter..still = true);
    }
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _c!,
        builder: (_, __) => CustomPaint(
            size: Size(widget.size, widget.size), painter: painter),
      ),
    );
  }
}

/// The heart in a unit square.
Path crystalHeartPath() {
  final p = Path();
  p.moveTo(0.5, 0.94);
  p.cubicTo(0.11, 0.67, 0.02, 0.46, 0.06, 0.29);
  p.cubicTo(0.11, 0.07, 0.34, 0.03, 0.5, 0.23);
  p.cubicTo(0.66, 0.03, 0.89, 0.07, 0.94, 0.29);
  p.cubicTo(0.98, 0.46, 0.89, 0.67, 0.5, 0.94);
  p.close();
  return p;
}

/// The disc the five faces are cut on.
Path crystalDiscPath() => Path()..addOval(Rect.fromCircle(center: const Offset(0.5, 0.5), radius: 0.48));

/// One facet: its outline and where it sits, in unit space.
class CrystalFacet {
  final List<Offset> points;
  final Offset centroid;
  const CrystalFacet(this.points, this.centroid);
}

/// The cut: triangles from [centre] fanning out to evenly spaced points on the shape's rim.
///
/// Coarse on purpose. A dozen big triangles is what reads as a gem at 18 px; more than that turns
/// into the mosaic the reference is not.
List<CrystalFacet> fanFacets(Path shape, Offset centre, int rim) {
  final metric = shape.computeMetrics().first;
  final pts = [
    for (var i = 0; i < rim; i++)
      metric.getTangentForOffset(metric.length * i / rim)!.position,
  ];
  final out = <CrystalFacet>[];
  for (var i = 0; i < pts.length; i++) {
    final a = pts[i], b = pts[(i + 1) % pts.length];
    final poly = [centre, a, b];
    out.add(CrystalFacet(poly, Offset((centre.dx + a.dx + b.dx) / 3, (centre.dy + a.dy + b.dy) / 3)));
  }
  return out;
}

final Map<String, List<CrystalFacet>> _cutCache = {};
List<CrystalFacet> heartFacets() => _cutCache.putIfAbsent(
    'heart', () => fanFacets(crystalHeartPath(), const Offset(0.5, 0.28), 12));

/// The one gradient the whole stone shares. Each facet samples it where the facet sits, so the
/// colours run continuously across the cut instead of restarting inside every triangle.
const List<Color> stoneRamp = [
  Color(0xFFEFF7FF), // ice white, upper left
  Color(0xFFA8D8FF), // pale blue
  Color(0xFF7C8CFF), // periwinkle
  Color(0xFF9B5CFF), // violet
  Color(0xFFE23BFF), // magenta
  Color(0xFFFF3B6B), // red
  Color(0xFFB02A6E), // deep rose
  Color(0xFF5E2456), // plum at the point
];

/// Where a point sits along the stone's gradient: upper left to lower right, then down to the point.
double stoneT(Offset c) {
  final along = (c.dx * 0.62 + (1 - c.dy) * 0.38);
  return along.clamp(0.0, 1.0);
}

Color stoneColorAt(double t, List<Color> ramp) {
  final scaled = t * (ramp.length - 1);
  final i = scaled.floor().clamp(0, ramp.length - 2);
  return Color.lerp(ramp[i], ramp[i + 1], scaled - i)!;
}

/// How much light a facet catches, lit from the upper left.
double facetLight(Offset c) {
  const lx = -0.62, ly = -0.78;
  final vx = c.dx - 0.5, vy = c.dy - 0.42;
  final len = math.sqrt(vx * vx + vy * vy);
  if (len == 0) return 1;
  return ((vx / len) * lx + (vy / len) * ly).clamp(-1.0, 1.0);
}

/// Paints any of the premium stones: [heart] chooses the heart, otherwise the disc the five faces
/// sit on, with [ramp] for its colour and an optional expression drawn on top.
class CrystalPainter extends CustomPainter {
  CrystalPainter({this.heart = true, this.clock, this.ramp, this.expression});
  final bool heart;
  final Animation<double>? clock;
  final List<Color>? ramp;
  final void Function(Canvas canvas, double s)? expression;
  bool still = false;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final t = still || clock == null ? 0.0 : clock!.value;
    final colours = ramp ?? stoneRamp;
    final shape = heart ? crystalHeartPath() : crystalDiscPath();
    final facets = heart
        ? heartFacets()
        : _cutCache.putIfAbsent(
            'disc${colours.length}${colours.first.value}',
            () => fanFacets(crystalDiscPath(), const Offset(0.5, 0.42), 11));

    final pulse = 1 + 0.035 * math.sin(t * 2 * math.pi);
    canvas.save();
    canvas.translate(s / 2, s / 2);
    canvas.scale(pulse);
    canvas.translate(-s / 2, -s / 2);

    final stone = shape.transform((Matrix4.identity()..scale(s, s, 1.0)).storage);
    canvas.save();
    canvas.clipPath(stone);

    for (final f in facets) {
      final poly = Path()
        ..addPolygon([for (final p in f.points) Offset(p.dx * s, p.dy * s)], true);
      final base = stoneColorAt(stoneT(f.centroid), colours);
      final l = facetLight(f.centroid);
      /* one facet is not one flat colour: it is brighter where it faces the light and darker at the
         far end, which is what a flat face of a stone actually does */
      final near = Color.lerp(base, Colors.white, 0.26 + 0.30 * math.max(l, 0))!;
      final far = Color.lerp(base, const Color(0xFF1A0B2E), 0.42 + 0.22 * math.max(-l, 0))!;
      canvas.drawPath(
        poly,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [near, base, far],
            stops: const [0.0, 0.45, 1.0],
          ).createShader(poly.getBounds()),
      );
    }

    /* the inner glow: light that passed through the stone rather than off it */
    canvas.drawCircle(
      Offset(s * 0.40, s * 0.34),
      s * 0.46,
      Paint()
        ..shader = RadialGradient(colors: [
          Colors.white.withValues(alpha: 0.30),
          Colors.white.withValues(alpha: 0.0),
        ]).createShader(Rect.fromCircle(
            center: Offset(s * 0.40, s * 0.34), radius: s * 0.46)),
    );

    // the edges between facets: bright where two faces meet, and nowhere else
    final edge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(0.6, s * 0.006)
      ..color = Colors.white.withValues(alpha: 0.38);
    for (final f in facets) {
      final poly = Path()
        ..addPolygon([for (final p in f.points) Offset(p.dx * s, p.dy * s)], true);
      canvas.drawPath(poly, edge);
    }

    expression?.call(canvas, s);

    // the gloss sweep
    final phase = (t * 1.6) % 1.0;
    if (phase < 0.55) {
      final k = phase / 0.55;
      canvas.save();
      canvas.translate(s * (-0.4 + k * 1.8), s * 0.5);
      canvas.rotate(0.42);
      final band = Rect.fromCenter(center: Offset.zero, width: s * 0.22, height: s * 1.8);
      canvas.drawRect(
        band,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: [
              Colors.white.withValues(alpha: 0.0),
              Colors.white.withValues(alpha: 0.34),
              Colors.white.withValues(alpha: 0.0),
            ],
          ).createShader(band),
      );
      canvas.restore();
    }

    canvas.restore(); // clip

    // speculars, drawn over the cut: one strong on the lit lobe, one small bounce low right
    void spark(List<Offset> unit, double alpha) {
      final poly = Path()
        ..addPolygon([for (final p in unit) Offset(p.dx * s, p.dy * s)], true);
      canvas.drawPath(
        poly,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Colors.white.withValues(alpha: alpha),
              Colors.white.withValues(alpha: 0.0),
            ],
          ).createShader(poly.getBounds()),
      );
    }

    if (heart) {
      spark(const [
        Offset(0.30, 0.22),
        Offset(0.46, 0.16),
        Offset(0.47, 0.34),
        Offset(0.32, 0.36),
      ], 0.95);
      spark(const [
        Offset(0.58, 0.52),
        Offset(0.70, 0.48),
        Offset(0.72, 0.62),
        Offset(0.60, 0.64),
      ], 0.40);
    } else {
      spark(const [
        Offset(0.28, 0.26),
        Offset(0.46, 0.20),
        Offset(0.47, 0.40),
        Offset(0.30, 0.42),
      ], 0.85);
      spark(const [
        Offset(0.60, 0.58),
        Offset(0.72, 0.55),
        Offset(0.73, 0.68),
        Offset(0.62, 0.70),
      ], 0.35);
    }

    canvas.restore(); // pulse
  }

  @override
  bool shouldRepaint(CrystalPainter old) => true;
}
