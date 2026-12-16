import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'crystal_heart.dart' show CrystalPainter, fanFacets, crystalDiscPath;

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

const Map<String, List<Color>> _ramps2 = {};

class _FacePainter extends CustomPainter {
  _FacePainter(this.type, this.clock);
  final String type;
  final Animation<double>? clock;
  bool still = false;

  @override
  void paint(Canvas canvas, Size size) {
    final ramp = _ramps[type] ?? _ramps['wow']!;
    CrystalPainter(
      heart: false,
      clock: clock,
      ramp: ramp,
      expression: (c, s) => _expression(c, s, type),
    )
      ..still = still
      ..paint(canvas, size);
  }

  @override
  bool shouldRepaint(_FacePainter old) => true;
}

/// The face, cut in a deep tone on top of the stone. Bold shapes only: these are drawn at 18 px.
void _expression(Canvas canvas, double s, String type) {
  final ink = Paint()..color = const Color(0xFF150A24).withValues(alpha: 0.88);
  final eyeY = s * 0.40;
  void eye(double x) => canvas.drawOval(
      Rect.fromCenter(center: Offset(s * x, eyeY), width: s * 0.15, height: s * 0.18), ink);

  switch (type) {
    case 'haha':
      eye(0.34);
      eye(0.66);
      canvas.drawPath(
          Path()
            ..moveTo(s * 0.30, s * 0.56)
            ..quadraticBezierTo(s * 0.50, s * 0.88, s * 0.70, s * 0.56)
            ..close(),
          ink);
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
      canvas.drawPath(
          Path()
            ..moveTo(s * 0.30, s * 0.76)
            ..quadraticBezierTo(s * 0.50, s * 0.52, s * 0.70, s * 0.76)
            ..close(),
          ink);
      canvas.drawPath(
          Path()
            ..moveTo(s * 0.30, s * 0.50)
            ..quadraticBezierTo(s * 0.26, s * 0.62, s * 0.30, s * 0.64)
            ..quadraticBezierTo(s * 0.34, s * 0.62, s * 0.30, s * 0.50)
            ..close(),
          Paint()..color = const Color(0xFFBFEFFF).withValues(alpha: 0.92));
      break;
    case 'angry':
      for (final x in [0.34, 0.66]) {
        canvas.drawPath(
            Path()
              ..moveTo(s * (x - 0.09), eyeY - s * 0.06)
              ..lineTo(s * (x + 0.09), eyeY)
              ..lineTo(s * (x + 0.09), eyeY + s * 0.06)
              ..lineTo(s * (x - 0.09), eyeY)
              ..close(),
            ink);
      }
      canvas.drawPath(
          Path()
            ..moveTo(s * 0.32, s * 0.76)
            ..quadraticBezierTo(s * 0.50, s * 0.58, s * 0.68, s * 0.76)
            ..close(),
          ink);
      break;
    case 'yay':
      canvas.drawPath(
          Path()
            ..moveTo(s * 0.26, s * 0.45)
            ..quadraticBezierTo(s * 0.34, s * 0.34, s * 0.42, s * 0.45)
            ..close(),
          ink);
      canvas.drawPath(
          Path()
            ..moveTo(s * 0.58, s * 0.45)
            ..quadraticBezierTo(s * 0.66, s * 0.34, s * 0.74, s * 0.45)
            ..close(),
          ink);
      canvas.drawPath(
          Path()
            ..moveTo(s * 0.32, s * 0.58)
            ..quadraticBezierTo(s * 0.50, s * 0.86, s * 0.68, s * 0.58)
            ..close(),
          ink);
      break;
  }
}
