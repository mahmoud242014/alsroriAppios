import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'crystal_heart.dart' show clipHalfPlane;

/// The premium skins for the five faces: haha, wow, sad, angry and yay.
///
/// Same family as the crystal heart and the glossy thumb: one stone, cut by fixed seeds, lit from
/// the upper left, with a slow pulse and a gloss sweep. What changes per type is the colour of the
/// stone and the expression cut into it. The expression is a bold dark shape rather than fine
/// detail, because these are drawn at 18 px in a count row and at 96 px in a picker, and only a
/// bold shape survives that range.
class CrystalFace extends StatefulWidget {
  const CrystalFace({
    super.key,
    required this.type,
    this.size = 22,
    this.play = true,
    this.reducedMotion,
  });

  /// haha, wow, sad, angry or yay.
  final String type;
  final double size;
  final bool play;
  final bool? reducedMotion;

  @override
  State<CrystalFace> createState() => _CrystalFaceState();
}

class _CrystalFaceState extends State<CrystalFace>
    with SingleTickerProviderStateMixin {
  AnimationController? _c;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = widget.reducedMotion ??
        WidgetsBinding.instance.platformDispatcher.accessibilityFeatures.disableAnimations;
    if (reduced && _c != null) {
      _c!.dispose();
      _c = null;
    } else if (!reduced && widget.play && _c == null) {
      _c = AnimationController(vsync: this, duration: const Duration(seconds: 4))..repeat();
    }
  }

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final painter = _FacePainter(widget.type, _c);
    if (_c == null) {
      return CustomPaint(size: Size(widget.size, widget.size), painter: painter..still = true);
    }
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _c!,
        builder: (_, __) => CustomPaint(size: Size(widget.size, widget.size), painter: painter),
      ),
    );
  }
}

/// One colour per type, so the set reads as one family and each face is still its own.
const Map<String, List<Color>> _ramps = {
  'haha': [Color(0xFF4FD1FF), Color(0xFF4E8BFF), Color(0xFF7A5CFF), Color(0xFF9B3BF5)],
  'wow': [Color(0xFF9BE7FF), Color(0xFF59C7F5), Color(0xFF4E8BFF), Color(0xFF6B5CFF)],
  'sad': [Color(0xFF8FD3FF), Color(0xFF5B8DFF), Color(0xFF3F63D8), Color(0xFF2B3E9E)],
  'angry': [Color(0xFFFFB37A), Color(0xFFFF6B4A), Color(0xFFE02B4B), Color(0xFF8E1B3A)],
  'yay': [Color(0xFFFFE38A), Color(0xFFFFB347), Color(0xFFFF7AB0), Color(0xFFE02BD8)],
};

const List<Offset> _seeds = [
  Offset(0.50, 0.22), Offset(0.30, 0.30), Offset(0.70, 0.30),
  Offset(0.20, 0.50), Offset(0.80, 0.50), Offset(0.50, 0.50),
  Offset(0.34, 0.68), Offset(0.66, 0.68), Offset(0.50, 0.80),
  Offset(0.38, 0.40), Offset(0.62, 0.40), Offset(0.50, 0.64),
];

List<({List<Offset> points, Offset centre})> _cut() {
  const steps = 160;
  final disc = [
    for (var i = 0; i < steps; i++)
      Offset(0.5 + 0.48 * math.cos(2 * math.pi * i / steps),
          0.5 + 0.48 * math.sin(2 * math.pi * i / steps)),
  ];
  final out = <({List<Offset> points, Offset centre})>[];
  for (final seed in _seeds) {
    var poly = disc;
    for (final other in _seeds) {
      if (identical(other, seed)) continue;
      poly = clipHalfPlane(poly, seed, other);
      if (poly.length < 3) break;
    }
    if (poly.length < 3) continue;
    var cx = 0.0, cy = 0.0;
    for (final p in poly) {
      cx += p.dx;
      cy += p.dy;
    }
    out.add((points: poly, centre: Offset(cx / poly.length, cy / poly.length)));
  }
  return out;
}

final List<({List<Offset> points, Offset centre})> _cachedCut = _cut();

double _light(Offset c) {
  const lx = -0.66, ly = -0.75;
  final vx = c.dx - 0.5, vy = c.dy - 0.5;
  final len = math.sqrt(vx * vx + vy * vy);
  if (len == 0) return 1;
  return ((vx / len) * lx + (vy / len) * ly).clamp(-1.0, 1.0);
}

class _FacePainter extends CustomPainter {
  _FacePainter(this.type, this.clock);
  final String type;
  final Animation<double>? clock;
  bool still = false;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final t = still || clock == null ? 0.0 : clock!.value;
    final ramp = _ramps[type] ?? _ramps['wow']!;
    final pulse = 1 + 0.035 * math.sin(t * 2 * math.pi);

    canvas.save();
    canvas.translate(s / 2, s / 2);
    canvas.scale(pulse);
    canvas.translate(-s / 2, -s / 2);

    final disc = Path()..addOval(Rect.fromCircle(center: Offset(s / 2, s / 2), radius: s * 0.48));
    canvas.save();
    canvas.clipPath(disc);
    for (final f in _cachedCut) {
      final poly = Path()..addPolygon([for (final p in f.points) Offset(p.dx * s, p.dy * s)], true);
      final tt = (f.centre.dx * 0.6 + (1 - f.centre.dy) * 0.4).clamp(0.0, 1.0);
      final scaled = tt * (ramp.length - 1);
      final i = scaled.floor().clamp(0, ramp.length - 2);
      final base = Color.lerp(ramp[i], ramp[i + 1], scaled - i)!;
      final l = _light(f.centre);
      final face = l >= 0
          ? Color.lerp(base, Colors.white, 0.30 * l)!
          : Color.lerp(base, const Color(0xFF120826), 0.55 * -l)!;
      canvas.drawPath(poly, Paint()..shader = LinearGradient(
        begin: Alignment.topLeft, end: Alignment.bottomRight,
        colors: [Color.lerp(face, Colors.white, 0.20)!, face, Color.lerp(face, const Color(0xFF0C0618), 0.42)!],
        stops: const [0.0, 0.52, 1.0],
      ).createShader(poly.getBounds()));
      canvas.drawPath(poly, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.004
        ..color = Colors.white.withValues(alpha: l > 0 ? 0.28 : 0.12));
    }

    // the expression, cut in a deep tone so it reads at 18 px
    final ink = Paint()..color = const Color(0xFF150A24).withValues(alpha: 0.86);
    final eyeR = s * 0.075;
    final eyeY = s * 0.40;
    void eye(double x, {bool angry = false}) {
      if (angry) {
        final p = Path()
          ..moveTo(s * (x - 0.09), eyeY - s * 0.05)
          ..lineTo(s * (x + 0.09), eyeY + s * 0.01)
          ..lineTo(s * (x + 0.09), eyeY + s * 0.07)
          ..lineTo(s * (x - 0.09), eyeY + s * 0.01)
          ..close();
        canvas.drawPath(p, ink);
      } else {
        canvas.drawOval(
            Rect.fromCenter(center: Offset(s * x, eyeY), width: eyeR * 2.1, height: eyeR * 2.4), ink);
      }
    }

    switch (type) {
      case 'haha':
        eye(0.34);
        eye(0.66);
        final mouth = Path()
          ..moveTo(s * 0.30, s * 0.56)
          ..quadraticBezierTo(s * 0.50, s * 0.86, s * 0.70, s * 0.56)
          ..close();
        canvas.drawPath(mouth, ink);
        break;
      case 'wow':
        eye(0.34);
        eye(0.66);
        canvas.drawOval(
            Rect.fromCenter(center: Offset(s * 0.50, s * 0.66), width: s * 0.20, height: s * 0.26), ink);
        break;
      case 'sad':
        eye(0.34);
        eye(0.66);
        final mouth = Path()
          ..moveTo(s * 0.30, s * 0.74)
          ..quadraticBezierTo(s * 0.50, s * 0.52, s * 0.70, s * 0.74)
          ..close();
        canvas.drawPath(mouth, ink);
        // one tear, the thing that makes a sad face legible at a glance
        canvas.drawPath(
            Path()
              ..moveTo(s * 0.30, s * 0.50)
              ..quadraticBezierTo(s * 0.26, s * 0.62, s * 0.30, s * 0.64)
              ..quadraticBezierTo(s * 0.34, s * 0.62, s * 0.30, s * 0.50)
              ..close(),
            Paint()..color = const Color(0xFFBFEFFF).withValues(alpha: 0.92));
        break;
      case 'angry':
        eye(0.34, angry: true);
        eye(0.66, angry: true);
        final mouth = Path()
          ..moveTo(s * 0.32, s * 0.74)
          ..quadraticBezierTo(s * 0.50, s * 0.58, s * 0.68, s * 0.74)
          ..close();
        canvas.drawPath(mouth, ink);
        break;
      case 'yay':
        // closed, happy eyes and an open smile: the same shape language as haha, brighter stone
        final l = Path()
          ..moveTo(s * 0.26, s * 0.44)
          ..quadraticBezierTo(s * 0.34, s * 0.34, s * 0.42, s * 0.44)
          ..close();
        final r = Path()
          ..moveTo(s * 0.58, s * 0.44)
          ..quadraticBezierTo(s * 0.66, s * 0.34, s * 0.74, s * 0.44)
          ..close();
        canvas.drawPath(l, ink);
        canvas.drawPath(r, ink);
        final mouth = Path()
          ..moveTo(s * 0.32, s * 0.58)
          ..quadraticBezierTo(s * 0.50, s * 0.84, s * 0.68, s * 0.58)
          ..close();
        canvas.drawPath(mouth, ink);
        break;
    }

    // the gloss sweep, the same one the heart carries
    final phase = (t * 1.6) % 1.0;
    if (phase < 0.55) {
      final k = phase / 0.55;
      canvas.save();
      canvas.translate(s * (-0.4 + k * 1.8), s * 0.5);
      canvas.rotate(0.45);
      final band = Rect.fromCenter(center: Offset.zero, width: s * 0.22, height: s * 1.6);
      canvas.drawRect(band, Paint()
        ..blendMode = BlendMode.plus
        ..shader = LinearGradient(
          begin: Alignment.centerLeft, end: Alignment.centerRight,
          colors: [Colors.white.withValues(alpha: 0.0), Colors.white.withValues(alpha: 0.38), Colors.white.withValues(alpha: 0.0)],
        ).createShader(band));
      canvas.restore();
    }
    canvas.restore(); // clip

    canvas.drawPath(disc, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = s * 0.016
      ..shader = const LinearGradient(
        begin: Alignment.topLeft, end: Alignment.bottomRight,
        colors: [Color(0xFFFFFFFF), Color(0x66FFFFFF), Color(0x22FFFFFF)],
      ).createShader(Rect.fromCircle(center: Offset(s / 2, s / 2), radius: s / 2)));

    canvas.restore();
  }

  @override
  bool shouldRepaint(_FacePainter old) => true;
}
