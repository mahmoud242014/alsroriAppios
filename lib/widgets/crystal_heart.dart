import 'dart:math' as math;

import 'package:flutter/material.dart';

/// The crystal heart a verified member's love wears.
///
/// The site's classic love is a picture; this one is drawn, so it can hold a highlight that moves,
/// a gloss sweep and a slow pulse at any size without a sprite sheet. It is cut the way a faceted
/// stone is: the heart outline is cut into cells by the perpendicular bisectors between a fixed set
/// of seeds, each cell filled with its own slice of one iridescent ramp, then the whole shape gets a
/// rim, a specular bloom and the moving gloss. Seeds are fixed, so the stone is the same stone on
/// every device and every frame; only the light moves.
///
/// Reduced motion keeps the stone and drops the motion, the same bargain [LikeSphere] makes.
class CrystalHeart extends StatefulWidget {
  const CrystalHeart({
    super.key,
    this.size = 22,
    this.play = true,
    this.reducedMotion,
  });

  final double size;

  /// False draws the still stone: no pulse, no sweep, no clock.
  final bool play;

  final bool? reducedMotion;

  @override
  State<CrystalHeart> createState() => _CrystalHeartState();
}

class _CrystalHeartState extends State<CrystalHeart>
    with SingleTickerProviderStateMixin {
  AnimationController? _c;

  void _start() {
    _c = AnimationController(vsync: this, duration: const Duration(seconds: 4))
      ..repeat();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = widget.reducedMotion ??
        (WidgetsBinding.instance.platformDispatcher.accessibilityFeatures
                .disableAnimations);
    if (reduced && _c != null) {
      _c!.dispose();
      _c = null;
    } else if (!reduced && widget.play && _c == null) {
      _start();
    }
  }

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final painter = _CrystalPainter(_c);
    final size = widget.size;
    if (_c == null) {
      return CustomPaint(
        size: Size(size, size),
        painter: painter.._still = true,
      );
    }
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _c!,
        builder: (_, __) => CustomPaint(
          size: Size(size, size),
          painter: painter,
        ),
      ),
    );
  }
}

/* ---------------------------------------------------------------------------------------------- */
/* the stone itself                                                                                */

/// The heart in a unit square, as a path the facets can be clipped to.
Path crystalHeartPath() {
  final p = Path();
  p.moveTo(0.5, 0.93);
  // left lobe
  p.cubicTo(0.10, 0.66, 0.02, 0.46, 0.06, 0.29);
  p.cubicTo(0.11, 0.08, 0.34, 0.04, 0.5, 0.24);
  // right lobe
  p.cubicTo(0.66, 0.04, 0.89, 0.08, 0.94, 0.29);
  p.cubicTo(0.98, 0.46, 0.90, 0.66, 0.5, 0.93);
  p.close();
  return p;
}

/// Seeds for the cut. Fixed on purpose: a stone that reshuffles its facets every frame is noise.
const List<Offset> _seeds = [
  Offset(0.50, 0.30),
  Offset(0.33, 0.26),
  Offset(0.67, 0.26),
  Offset(0.20, 0.34),
  Offset(0.80, 0.34),
  Offset(0.50, 0.50),
  Offset(0.30, 0.47),
  Offset(0.70, 0.47),
  Offset(0.14, 0.50),
  Offset(0.86, 0.50),
  Offset(0.40, 0.66),
  Offset(0.60, 0.66),
  Offset(0.50, 0.80),
  Offset(0.24, 0.62),
  Offset(0.76, 0.62),
  /* a second, finer cut: the small stones between the big ones are what stop the shape reading as
     a mosaic of equal tiles */
  Offset(0.42, 0.16),
  Offset(0.58, 0.16),
  Offset(0.26, 0.40),
  Offset(0.74, 0.40),
  Offset(0.36, 0.58),
  Offset(0.64, 0.58),
  Offset(0.50, 0.66),
  Offset(0.50, 0.40),
  Offset(0.18, 0.46),
  Offset(0.82, 0.46),
];

/// The heart outline sampled into a polygon, which is what the clipping works on.
List<Offset> _outline(int steps) {
  final metric = crystalHeartPath().computeMetrics().first;
  return [
    for (var i = 0; i < steps; i++)
      metric.getTangentForOffset(metric.length * i / steps)!.position,
  ];
}

/// One cell of the cut, in unit space.
class CrystalFacet {
  final List<Offset> points;
  final Offset centroid;
  const CrystalFacet(this.points, this.centroid);
}

List<CrystalFacet>? _cache;

/// The cut: every seed keeps the part of the stone closer to it than to any other seed.
List<CrystalFacet> crystalFacets() {
  if (_cache != null) return _cache!;
  final stone = _outline(220);
  final out = <CrystalFacet>[];
  for (final seed in _seeds) {
    var poly = stone;
    for (final other in _seeds) {
      if (identical(other, seed)) continue;
      poly = clipHalfPlane(poly, seed, other);
      if (poly.isEmpty) break;
    }
    if (poly.length < 3) continue;
    var cx = 0.0, cy = 0.0;
    for (final p in poly) {
      cx += p.dx;
      cy += p.dy;
    }
    out.add(CrystalFacet(poly, Offset(cx / poly.length, cy / poly.length)));
  }
  return _cache = out;
}

/// Keeps the side of the perpendicular bisector between [a] and [b] that is nearer [a].
/// Keeps the side of the perpendicular bisector between [a] and [b] that is nearer [a].
List<Offset> clipHalfPlane(List<Offset> poly, Offset a, Offset b) {
  final mid = Offset((a.dx + b.dx) / 2, (a.dy + b.dy) / 2);
  final n = Offset(b.dx - a.dx, b.dy - a.dy); // points away from a
  bool inside(Offset p) =>
      (p.dx - mid.dx) * n.dx + (p.dy - mid.dy) * n.dy <= 0;
  final out = <Offset>[];
  for (var i = 0; i < poly.length; i++) {
    final cur = poly[i];
    final nxt = poly[(i + 1) % poly.length];
    final ci = inside(cur), ni = inside(nxt);
    if (ci) out.add(cur);
    if (ci != ni) {
      final d1 = (cur.dx - mid.dx) * n.dx + (cur.dy - mid.dy) * n.dy;
      final d2 = (nxt.dx - mid.dx) * n.dx + (nxt.dy - mid.dy) * n.dy;
      final t = d1 / (d1 - d2);
      out.add(Offset(cur.dx + (nxt.dx - cur.dx) * t, cur.dy + (nxt.dy - cur.dy) * t));
    }
  }
  return out;
}

/// The iridescent ramp, as stops a facet can be given a slice of.
const List<Color> _iridescent = [
  Color(0xFF37C8F0), // ice
  Color(0xFF5B6BFF), // periwinkle
  Color(0xFF9B3BF5), // violet
  Color(0xFFE02BD8), // magenta
  Color(0xFFFF2E6E), // rose
  Color(0xFFFF7FA8), // pale rose
];

/// How much light a facet catches: the stone is lit from the upper left, so a facet whose centre
/// faces that way is bright and one on the far side falls into shadow. This is what makes the cut
/// read as a solid rather than a flat mosaic.
double _lightAt(Offset c) {
  const lx = -0.66, ly = -0.75;
  final vx = c.dx - 0.5, vy = c.dy - 0.42;
  final len = math.sqrt(vx * vx + vy * vy);
  if (len == 0) return 1;
  return ((vx / len) * lx + (vy / len) * ly).clamp(-1.0, 1.0);
}

Color _facetColor(Offset c) {
  /* the ramp runs left to right and cools towards the bottom, which is how a stone lit from the
     upper left actually reads */
  final t = (c.dx * 0.75 + (1 - c.dy) * 0.25).clamp(0.0, 1.0);
  final scaled = t * (_iridescent.length - 1);
  final i = scaled.floor().clamp(0, _iridescent.length - 2);
  return Color.lerp(_iridescent[i], _iridescent[i + 1], scaled - i)!;
}

class _CrystalPainter extends CustomPainter {
  final Animation<double>? clock;
  bool _still = false;
  _CrystalPainter(this.clock);

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final rect = Rect.fromLTWH(0, 0, s, s);
    final t = _still || clock == null ? 0.0 : clock!.value;

    /* slow pulse: a breath, not a bounce */
    final pulse = 1 + 0.035 * math.sin(t * 2 * math.pi);
    canvas.save();
    canvas.translate(s / 2, s / 2);
    canvas.scale(pulse);
    canvas.translate(-s / 2, -s / 2);

    final heart = crystalHeartPath().transform(
        (Matrix4.identity()..scale(s, s, 1.0)).storage);
    canvas.save();
    canvas.clipPath(heart);

    // the stone: one facet at a time, each with its own slice of the ramp
    for (final f in crystalFacets()) {
      final poly = Path()
        ..addPolygon([for (final p in f.points) Offset(p.dx * s, p.dy * s)], true);
      final base = _facetColor(f.centroid);
      final l = _lightAt(f.centroid);
      final face = l >= 0
          ? Color.lerp(base, Colors.white, 0.34 * l)!
          : Color.lerp(base, const Color(0xFF120826), 0.60 * -l)!;
      final shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color.lerp(face, Colors.white, 0.22)!,
          face,
          Color.lerp(face, const Color(0xFF0C0618), 0.45)!,
        ],
        stops: const [0.0, 0.52, 1.0],
      ).createShader(poly.getBounds());
      canvas.drawPath(poly, Paint()..shader = shader);
      canvas.drawPath(
        poly,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = s * 0.005
          ..color = Colors.white.withValues(alpha: l > 0 ? 0.34 : 0.16),
      );
    }

    /* the deep end: the bottom of a stone loses the light, and without this the shape reads flat
       no matter how the facets are shaded */
    canvas.drawRect(
      Rect.fromLTWH(0, s * 0.45, s, s * 0.55),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            const Color(0x00000000),
            const Color(0xFF160A2E).withValues(alpha: 0.55),
          ],
        ).createShader(Rect.fromLTWH(0, s * 0.45, s, s * 0.55)),
    );

    /* two facets catch the light full on, and one far below catches the bounce: the pair is what
       reads as glass rather than as painted glass */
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
              Colors.white.withValues(alpha: 0.02),
            ],
          ).createShader(poly.getBounds()),
      );
    }

    spark(const [
      Offset(0.34, 0.19),
      Offset(0.47, 0.14),
      Offset(0.50, 0.30),
      Offset(0.37, 0.31),
    ], 0.92);
    spark(const [
      Offset(0.58, 0.44),
      Offset(0.68, 0.40),
      Offset(0.70, 0.53),
      Offset(0.60, 0.55),
    ], 0.42);

    /* the sheen over the whole stone: glass is never evenly bright from top to bottom */
    canvas.drawRect(
      Rect.fromLTWH(0, 0, s, s * 0.55),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: 0.16),
            Colors.white.withValues(alpha: 0.0),
          ],
        ).createShader(Rect.fromLTWH(0, 0, s, s * 0.55)),
    );

    // specular bloom, upper left, where the light comes from
    canvas.drawCircle(
      Offset(s * 0.34, s * 0.28),
      s * 0.42,
      Paint()
        ..shader = RadialGradient(colors: [
          Colors.white.withValues(alpha: 0.55),
          Colors.white.withValues(alpha: 0.0),
        ]).createShader(Rect.fromCircle(
            center: Offset(s * 0.34, s * 0.28), radius: s * 0.42)),
    );

    // the gloss sweep: one band crossing the stone, then a pause before it comes round again
    final sweepPhase = (t * 1.6) % 1.0;
    if (sweepPhase < 0.55) {
      final k = sweepPhase / 0.55;
      final bandX = -0.4 + k * 1.8;
      canvas.save();
      canvas.translate(s * bandX, s * 0.5);
      canvas.rotate(0.45);
      final band = Rect.fromCenter(
          center: Offset.zero, width: s * 0.26, height: s * 1.8);
      canvas.drawRect(
        band,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: [
              Colors.white.withValues(alpha: 0.0),
              Colors.white.withValues(alpha: 0.42),
              Colors.white.withValues(alpha: 0.0),
            ],
          ).createShader(band),
      );
      canvas.restore();
    }

    canvas.restore(); // clip

    // rim: the edge of the stone catches the light all the way round
    canvas.drawPath(
        heart,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = s * 0.018
          ..shader = const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFFFFFFFF), Color(0x66FFFFFF), Color(0x33FFFFFF)],
          ).createShader(rect));

    canvas.restore(); // pulse
  }

  @override
  bool shouldRepaint(_CrystalPainter old) => true;
}
