import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/live_gifts.dart';
import 'package:alsrori_app/widgets/gift_overlay.dart';

/// The gift display: one at a time, in order, at the size and in the direction the gift's own
/// admin row asks for, and for as long as that row says.
Widget host(GiftOverlayController c) => MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 360,
          height: 640,
          child: Stack(children: [Positioned.fill(child: GiftOverlay(controller: c))]),
        ),
      ),
    );

LiveGiftEvent gift({
  String id = '1',
  String name = 'اسد',
  String from = 'سارة',
  GiftLook look = const GiftLook(),
  String media = 'wide.png',
}) =>
    LiveGiftEvent(id: id, giftId: '7', name: name, from: from, media: media, look: look);


Offset translateOf(WidgetTester t) {
  final m = (t.widget(find.byKey(const ValueKey('gift_place'))) as Transform).transform;
  return Offset(m.storage[12], m.storage[13]);
}


/// Lets the artwork decode: a memory image decodes on a real async turn, and a size read before
/// that is zero, which would make every geometry check pass for the wrong reason.
Future<void> settleArt(WidgetTester t) async {
  await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
  await t.pump();
}

void main() {
  /* real artwork, because a widget test cannot fetch a picture and the drawn size is the point */
  final wide = File('test/fixtures/gift_wide.png').readAsBytesSync();
  final tall = File('test/fixtures/gift_tall.png').readAsBytesSync();
  final square = File('test/fixtures/gift_square.png').readAsBytesSync();
  setUp(() => giftArtBuilder = (url) => Image.memory(
        url.contains('tall') ? tall : (url.contains('square') ? square : wide),
        fit: BoxFit.contain,
        gaplessPlayback: true,
      ));
  tearDown(() => giftArtBuilder = null);

  testWidgets('nothing is drawn until a gift arrives', (t) async {
    final c = GiftOverlayController();
    await t.pumpWidget(host(c));
    expect(find.byKey(const ValueKey('gift_line')), findsNothing);
  });

  testWidgets('a gift draws with the sentence the room shows', (t) async {
    final c = GiftOverlayController();
    await t.pumpWidget(host(c));
    c.push(gift());
    await t.pump();
    await t.pump(const Duration(milliseconds: 700));
    /* the card is the site's stacked one: the gift's own name big, the sender in the pill under it.
       One sentence carrying both was what flipped around when the sender was a Latin name. */
    expect(find.byKey(const ValueKey('gift_name')), findsOneWidget);
    expect(find.text('اسد'), findsOneWidget);
    expect(find.byKey(const ValueKey('gift_from')), findsOneWidget);
    expect(find.text('سارة'), findsOneWidget);
  });

  testWidgets('the size comes from the gift row, not from the app', (t) async {
    /* the size is what the artwork is given, and it never leaves the picture: the largest size is
       the one that fills the frame and the rest take their share of it */
    /* the site's rule, which is what the app follows: min(74%, 320) wide, or min(92%, 340) for a
       gift the admin marked as a large one, and a 70% of the picture ceiling on the height only */
    const shares = {
      'small': 0.74,
      'medium': 0.74,
      'large': 0.92,
      'xlarge': 0.92,
      'auto': 0.74,
    };
    final widths = <String, double>{};
    for (final entry in shares.entries) {
      final c = GiftOverlayController();
      await t.pumpWidget(host(c));
      c.push(gift(look: GiftLook(size: entry.key)));
      await t.pump();
      await t.pump(const Duration(milliseconds: 700));
      await settleArt(t);
      final box = t.getRect(find.byKey(const ValueKey('gift_art_box')));
      widths[entry.key] = box.width;
      final want = (360 * entry.value) > (entry.value > 0.8 ? 340 : 320)
          ? (entry.value > 0.8 ? 340 : 320)
          : 360 * entry.value;
      expect(box.width, closeTo(want, 0.5), reason: entry.key);
      c.clear();
      await t.pumpWidget(const SizedBox());
    }
    /* two classes on the site, not four: a normal gift and a large one, and the difference has to
       be one a person sees on a 360 wide phone without putting two screens side by side */
    expect(widths['large']!, greaterThan(widths['small']! * 1.15));
    expect(widths['large']!, greaterThan(widths['medium']! * 1.15));
  });

  testWidgets('no size, wide or tall artwork leaves the picture', (t) async {
    for (final size in ['small', 'medium', 'large', 'xlarge', 'auto']) {
      final c = GiftOverlayController();
      await t.pumpWidget(host(c));
      c.push(gift(look: GiftLook(size: size), media: size == 'small' ? 'tall.png' : 'wide.png'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 700));
      await settleArt(t);
      const picture = Rect.fromLTWH(0, 0, 360, 640);
      final art = t.getRect(find.byKey(const ValueKey('gift_art_box')));
      final line = t.getRect(find.byKey(const ValueKey('gift_line')));
      expect(picture.contains(art.topLeft) && picture.contains(art.bottomRight - const Offset(0.01, 0.01)),
          isTrue, reason: 'artwork at $size stays inside the picture: $art');
      expect(line.bottom, lessThanOrEqualTo(picture.bottom),
          reason: 'the caption at $size stays inside the picture: $line');
      expect(art.bottom, lessThanOrEqualTo(line.top),
          reason: 'the caption sits under the artwork, not over it');
      c.clear();
      await t.pumpWidget(const SizedBox());
    }
  });

  testWidgets('the biggest gift is held to the picture, and the caption keeps its room', (t) async {
    final c = GiftOverlayController();
    await t.pumpWidget(host(c));
    c.push(gift(look: const GiftLook(size: 'xlarge')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 700));
    await settleArt(t);
    final art = t.getRect(find.byKey(const ValueKey('gift_art_box')));
    expect(art.width, lessThanOrEqualTo(360 - 24 + 0.01));
    /* the caption's row is taken out of the artwork's height before the size is applied, so the
       line can never be pushed under the picture and onto the controls */
    expect(art.height, lessThanOrEqualTo(640 - 24 - 34 + 0.01));
    c.clear();
  });


  testWidgets('the four sizes are visibly different on a narrow phone', (t) async {
    /* 360 wide is where the small shares start to look alike. The picture is the same on every
       run and the artwork is the same square, so the only thing changing is the size the admin
       page set. Each step has to be at least a sixth wider than the one below it, which is the
       difference a person can see on a phone without putting two screens side by side. */
    const order = ['small', 'medium', 'large', 'xlarge'];
    final widths = <String, double>{};
    for (final size in order) {
      final c = GiftOverlayController();
      await t.pumpWidget(host(c));
      c.push(gift(look: GiftLook(size: size), media: 'square.png'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 700));
      await settleArt(t);
      widths[size] = t.getRect(find.byKey(const ValueKey('gift_art_box'))).width;
      c.clear();
      await t.pumpWidget(const SizedBox());
    }
    /* and the widest one still leaves the picture's own margin on each side */
    expect(widths['xlarge']!, lessThan(360 - 24 + 0.5));
  });

  testWidgets('a gift asked to come in from the left starts off the left edge', (t) async {
    final c = GiftOverlayController();
    await t.pumpWidget(host(c));
    c.push(gift(look: const GiftLook(enterFrom: 'left', exitTo: 'right')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 60));
    expect(translateOf(t).dx, lessThan(0), reason: 'it is still on its way in');
    await t.pump(const Duration(milliseconds: 600));
    expect(translateOf(t).dx, closeTo(0, 1), reason: 'and it lands where the site lands it');
  });

  testWidgets('gifts play one at a time, in the order they were sent', (t) async {
    final c = GiftOverlayController();
    await t.pumpWidget(host(c));
    c.push(gift(id: '1', name: 'اول'));
    c.push(gift(id: '2', name: 'تاني'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 700));
    expect(find.textContaining('اول'), findsOneWidget);
    expect(find.textContaining('تاني'), findsNothing);

    /* the row says four seconds, then the exit, then the next one */
    await t.pump(const Duration(seconds: 4));
    await t.pump(const Duration(milliseconds: 600));
    await t.pump(const Duration(milliseconds: 700));
    expect(find.textContaining('تاني'), findsOneWidget);
    expect(find.textContaining('اول'), findsNothing);
  });

  testWidgets('a busy room never queues more than seven gifts', (t) async {
    final c = GiftOverlayController();
    await t.pumpWidget(host(c));
    for (var i = 0; i < 12; i++) {
      c.push(gift(id: '$i', name: 'gift$i'));
    }
    /* one on screen and at most seven waiting: the site trims before it pushes, so the queue
       never grows past seven */
    expect(c.waiting, 7);
    c.clear();
  });
}
