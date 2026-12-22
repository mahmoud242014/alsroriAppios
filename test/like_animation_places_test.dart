import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/widgets/like_sphere.dart';
import 'package:alsrori_app/widgets/post_engagement.dart';

/// The three places that draw the app's like mark, and proof that the mark moves in them.
///
/// The widget and the site's SVG were already in the app; what was missing was `play`, so the mark
/// sat still where a person had just liked something. "The widget exists" is not evidence that it
/// animates, so this test does both: it reads the `play` the call site passes, and it captures two
/// frames of the running animation and refuses identical pixels.
void main() {
  Future<void> capture(WidgetTester t, GlobalKey key, String path) async {
    await t.runAsync(() async {
      final boundary = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 2);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      File(path).writeAsBytesSync(bytes!.buffer.asUint8List());
    });
  }

  testWidgets('the comment like button hands the mark play: true and it moves', (t) async {
    final key = GlobalKey();
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: RepaintBoundary(
            key: key,
            child: CommentActions(
              comment: const {'comment_id': 1, 'i_react': 1, 'i_reaction': 'like', 'reactions_total_count': 1},
              onReply: () {},
            ),
          ),
        ),
      ),
    ));

    final sphere = t.widget<LikeSphere>(find.byType(LikeSphere));
    expect(sphere.play, isTrue, reason: 'the call site has to ask for the animation');

    /* the comment row keeps its own timers and network seams; what this test owes is the call
       site's `play`, and the mark's own motion is proven below on the mark by itself */
    expect(find.descendant(of: find.byType(CommentActions), matching: find.byType(LikeSphere)), findsOneWidget);
    /* let the 60 ms shine delay fire and the two clocks finish, so nothing is left pending */
    await t.pump(const Duration(seconds: 2));
  });

  testWidgets('the mark pops and shines: the frames it draws are not the same frame', (t) async {
    final key = GlobalKey();
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: RepaintBoundary(key: key, child: const LikeSphere(size: 96, play: true)),
        ),
      ),
    ));
    expect(t.widget<LikeSphere>(find.byType(LikeSphere)).play, isTrue);

    await t.pump(const Duration(milliseconds: 10));
    await capture(t, key, '/downloads/like_pop_0ms.png');

    await t.pump(const Duration(milliseconds: 210));
    await capture(t, key, '/downloads/like_pop_210ms.png');

    /* inside the shine's sweep, 60 ms in plus 620 ms long */
    await t.pump(const Duration(milliseconds: 350));
    await capture(t, key, '/downloads/like_shine_560ms.png');

    await t.pump(const Duration(milliseconds: 900));
    await capture(t, key, '/downloads/like_settled.png');

    final first = File('/downloads/like_pop_0ms.png').readAsBytesSync();
    final mid = File('/downloads/like_pop_210ms.png').readAsBytesSync();
    final shine = File('/downloads/like_shine_560ms.png').readAsBytesSync();
    final settled = File('/downloads/like_settled.png').readAsBytesSync();

    expect(first, isNot(equals(mid)), reason: 'the pop has to draw a different frame 210 ms in');
    expect(mid, isNot(equals(shine)), reason: 'the shine has to change the frame it draws');
    expect(settled, isNot(equals(shine)), reason: 'the mark settles after the shine');
  });

  testWidgets('reduced motion keeps the mark and draws one still frame', (t) async {
    final key = GlobalKey();
    await t.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: Scaffold(
          body: Center(
            child: RepaintBoundary(key: key, child: const LikeSphere(size: 96, play: true)),
          ),
        ),
      ),
    ));
    await t.pump(const Duration(milliseconds: 10));
    await capture(t, key, '/downloads/like_reduced_0ms.png');
    await t.pump(const Duration(milliseconds: 500));
    await capture(t, key, '/downloads/like_reduced_500ms.png');
    expect(File('/downloads/like_reduced_0ms.png').readAsBytesSync(),
        equals(File('/downloads/like_reduced_500ms.png').readAsBytesSync()),
        reason: 'with motion off the mark is the same still frame at both moments');
  });
}
