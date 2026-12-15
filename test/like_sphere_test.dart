import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/widgets/like_sphere.dart';

/// The mark itself is the site's file, so these tests are about the two things the app adds: the
/// site's own keyframes, and the two ways the mark must not animate.
void main() {
  test('the pop is the site\'s keyframes, on the site\'s curve', () {
    final start = likePopAt(0);
    expect(start.scale, closeTo(0.7, 1e-4));
    expect(start.angle, closeTo(-9, 1e-4));

    final end = likePopAt(1);
    expect(end.scale, closeTo(1.0, 1e-4));
    expect(end.angle, closeTo(0, 1e-4));

    /* the 55% keyframe is hit exactly when the first interval ends */
    final peak = likePopAt(0.55);
    expect(peak.scale, closeTo(1.18, 1e-4));
    expect(peak.angle, closeTo(4, 1e-4));

    /* and the curve overshoots inside the first interval, which is the character of this pop */
    var maxScale = 0.0;
    for (var i = 0; i <= 550; i++) {
      final s = likePopAt(i / 1000).scale;
      if (s > maxScale) maxScale = s;
    }
    expect(maxScale, greaterThan(1.18),
        reason: 'cubic-bezier(.2, 1.5, .4, 1) carries past the keyframe, as it does on the site');
  });

  test('the shine fades in to 15% and is gone at both ends', () {
    expect(likeShineOpacityAt(0), 0);
    expect(likeShineOpacityAt(1), 0);
    expect(likeShineOpacityAt(0.15), closeTo(1, 1e-4));
    expect(likeShineOpacityAt(0.5), lessThan(1));
    expect(likeShineOpacityAt(0.5), greaterThan(0));
  });

  testWidgets('a static mark draws the site file and starts no clock', (t) async {
    await t.pumpWidget(const MaterialApp(
      home: Scaffold(body: Center(child: LikeSphere(size: 22))),
    ));
    expect(find.byType(SvgPicture), findsOneWidget);
    expect(t.binding.transientCallbackCount, 0,
        reason: 'nothing to animate, so nothing ticks');
    expect(t.takeException(), isNull);
  });

  testWidgets('reduced motion keeps the mark and drops both animations',
      (t) async {
    await t.pumpWidget(const MediaQuery(
      data: MediaQueryData(disableAnimations: true),
      child: MaterialApp(
        home: Scaffold(body: Center(child: LikeSphere(size: 30, play: true))),
      ),
    ));
    await t.pump(const Duration(milliseconds: 500));
    expect(find.byType(SvgPicture), findsOneWidget);
    expect(t.binding.transientCallbackCount, 0,
        reason: 'the site honours prefers-reduced-motion, so the app does too');
  });

  testWidgets('playing runs the pop and then the shine, and settles', (t) async {
    await t.pumpWidget(const MaterialApp(
      home: Scaffold(body: Center(child: LikeSphere(size: 30, play: true))),
    ));
    await t.pump(const Duration(milliseconds: 100));
    expect(t.binding.transientCallbackCount, greaterThan(0),
        reason: 'the pop is running');

    await t.pump(const Duration(milliseconds: 400));
    await t.pump(const Duration(milliseconds: 120));
    expect(t.binding.transientCallbackCount, greaterThan(0),
        reason: 'the shine starts after the pop, not with it');

    await t.pump(const Duration(milliseconds: 700));
    expect(t.binding.transientCallbackCount, 0, reason: 'both animations end');
    expect(t.takeException(), isNull);
  });
}
