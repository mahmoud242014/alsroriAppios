import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/widgets/like_burst.dart';

import 'support/app_fonts.dart';

/// Where the reaction burst appears.
///
/// The client photographed the defect on 29/12: a like pressed at the right edge of a reel drew its
/// big thumb in the middle of the screen. The mark has to leave the thing that was touched - the
/// finger for a double tap, the button itself for a reaction button - and rise from there.
///
/// These drive the real overlay the app uses ([showLikeBurst]) and measure where the mark landed,
/// with a plain icon so nothing here depends on the network.
Widget _frame({required Widget child}) => MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(backgroundColor: const Color(0xFF0E1621), body: child),
    );

/// The same frame with a boundary around everything, the overlay included: the burst is drawn on
/// the overlay, so a boundary around the body alone would photograph an empty screen.
Widget _framed({required Widget child}) => RepaintBoundary(
      key: const Key('frame'),
      child: _frame(child: child),
    );

void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIconFont();
  });

  testWidgets('the burst leaves the finger that made it, not the middle of the screen', (t) async {
    await t.pumpWidget(_frame(
      child: Builder(
        builder: (bctx) => GestureDetector(
          key: const Key('surface'),
          behavior: HitTestBehavior.opaque,
          /* the same call the reel and the photo grid make */
          onDoubleTapDown: (d) => showLikeBurst(bctx, d.globalPosition,
              size: 120,
              icon: const Icon(Icons.thumb_up, size: 120, color: Color(0xFF1877F2))),
          onDoubleTap: () {},
          child: const SizedBox.expand(child: ColoredBox(color: Color(0xFF1B2534))),
        ),
      ),
    ));

    final screen = t.getRect(find.byType(Scaffold));
    /* a point well away from the middle: down and to the right, where a reel's like rail sits */
    final point = Offset(screen.right - 60, screen.bottom - 200);
    await t.tapAt(point);
    await t.pump(const Duration(milliseconds: 60));
    await t.tapAt(point);
    await t.pump(const Duration(milliseconds: 100));

    expect(find.byKey(const Key('like_burst_overlay')), findsOneWidget);
    final burst = t.getRect(find.byKey(const Key('like_burst_overlay')));
    expect((burst.center - point).distance, lessThan(45),
        reason: 'the mark starts on the touch, not in the middle');
    expect((burst.center - screen.center).distance, greaterThan(100),
        reason: 'the defect was a mark drawn in the middle of the screen');

    /* it clears itself: nothing is left on screen after the 850 ms run */
    await t.pump(const Duration(seconds: 1));
    await t.pump();
    expect(find.byKey(const Key('like_burst_overlay')), findsNothing);
  });

  testWidgets('a reaction button bursts out of the button', (t) async {
    await t.pumpWidget(_frame(
      child: Align(
        alignment: Alignment.bottomRight,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Builder(
            builder: (bctx) => IconButton(
              key: const Key('react_button'),
              icon: const Icon(Icons.thumb_up_alt_outlined, color: Colors.white),
              onPressed: () => showLikeBurst(bctx, burstPointFrom(bctx),
                  size: 120, icon: const Icon(Icons.thumb_up, size: 120)),
            ),
          ),
        ),
      ),
    ));

    final button = t.getRect(find.byKey(const Key('react_button')));
    await t.tap(find.byKey(const Key('react_button')));
    await t.pump(const Duration(milliseconds: 100));

    final burst = t.getRect(find.byKey(const Key('like_burst_overlay')));
    expect((burst.center - button.center).distance, lessThan(45),
        reason: 'the burst belongs to the button the finger pressed');
    expect((burst.center - t.getRect(find.byType(Scaffold)).center).distance, greaterThan(100));
    /* let the burst finish so no timer outlives the tree */
    await t.pump(const Duration(seconds: 1));
    await t.pump();
  });

  testWidgets('near the edge the mark is kept on screen instead of half cut', (t) async {
    t.view.physicalSize = const Size(360, 720);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);

    await t.pumpWidget(_frame(
      child: Builder(
        builder: (bctx) => TextButton(
          key: const Key('edge_button'),
          onPressed: () => showLikeBurst(bctx, const Offset(358, 714),
              size: 120, icon: const Icon(Icons.thumb_up, size: 120)),
          child: const Text('like'),
        ),
      ),
    ));
    await t.tap(find.byKey(const Key('edge_button')));
    await t.pump(const Duration(milliseconds: 100));

    final burst = t.getRect(find.byKey(const Key('like_burst_overlay')));
    expect(burst.left, greaterThanOrEqualTo(0));
    expect(burst.top, greaterThanOrEqualTo(0));
    expect(burst.right, lessThanOrEqualTo(360));
    expect(burst.bottom, lessThanOrEqualTo(720));
    await t.pump(const Duration(seconds: 1));
    await t.pump();
  });

  testWidgets('a render of the burst over a reel frame, saved for the client', (t) async {
    /* a phone-sized frame, so the mark is seen at the size a member sees it */
    t.view.physicalSize = const Size(780, 1688);
    t.view.devicePixelRatio = 2.0;
    addTearDown(t.view.reset);

    await t.pumpWidget(_framed(
      child: Stack(fit: StackFit.expand, children: [
          /* a reel frame stands in for the video: the point is where the mark lands */
          const DecoratedBox(
            decoration: BoxDecoration(
                gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0xFF3C4A5A), Color(0xFF0A1016)])),
          ),
          /* the rail, where the real one sits */
          Positioned(
            right: 14,
            bottom: 180,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Builder(
                builder: (bctx) => GestureDetector(
                  key: const Key('reel_like'),
                  onTap: () => showLikeBurst(bctx, burstPointFrom(bctx),
                      size: 130,
                      miniHearts: 6,
                      icon: const Icon(Icons.thumb_up,
                          size: 130, color: Color(0xFF1877F2))),
                  child: const Icon(Icons.favorite, color: Color(0xFFFF2D6E), size: 32),
                ),
              ),
              const SizedBox(height: 18),
              const Icon(Icons.mode_comment_outlined, color: Colors.white, size: 32),
              const SizedBox(height: 18),
              const Icon(Icons.send_outlined, color: Colors.white, size: 32),
            ]),
          ),
        ]),
    ));

    final like = t.getRect(find.byKey(const Key('reel_like')));
    await t.tap(find.byKey(const Key('reel_like')));
    /* the entry is built on its own frame first; the animation's clock starts there */
    await t.pump();

    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const Key('frame')));
    Future<void> shoot(String name) async {
      await t.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 2.0);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        await File('/downloads/$name').writeAsBytes(bytes!.buffer.asUint8List());
      });
    }

    /* three moments of the same burst: just out of the button, at the top of the pop, and on its
       way up. The frames are stitched into one picture afterwards. */
    await t.pump(const Duration(milliseconds: 90));
    await shoot('like_burst_frame_1.png');
    final burst = t.getRect(find.byKey(const Key('like_burst_overlay')));
    expect((burst.center - like.center).distance, lessThan(70),
        reason: 'the mark leaves the like button, not the middle of the screen');
    await t.pump(const Duration(milliseconds: 240));
    await shoot('like_burst_frame_2.png');
    await t.pump(const Duration(milliseconds: 300));
    await shoot('like_burst_frame_3.png');

    await t.pump(const Duration(seconds: 1));
    await t.pump();
  });
}
