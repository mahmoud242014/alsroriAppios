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
}) =>
    LiveGiftEvent(id: id, giftId: '7', name: name, from: from, look: look);

double scaleOf(WidgetTester t) =>
    (t.widget(find.byKey(const ValueKey('gift_scale'))) as Transform).transform.storage[0];

Offset translateOf(WidgetTester t) {
  final m = (t.widget(find.byKey(const ValueKey('gift_place'))) as Transform).transform;
  return Offset(m.storage[12], m.storage[13]);
}

void main() {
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
    expect(find.text('سارة أرسل هدية اسد'), findsOneWidget);
  });

  testWidgets('the size comes from the gift row, not from the app', (t) async {
    for (final entry in {
      'small': 0.55,
      'medium': 0.78,
      'large': 1.12,
      'xlarge': 1.45,
      'auto': 1.0,
    }.entries) {
      final c = GiftOverlayController();
      await t.pumpWidget(host(c));
      c.push(gift(look: GiftLook(size: entry.key)));
      await t.pump();
      await t.pump(const Duration(milliseconds: 700));
      expect(scaleOf(t), closeTo(entry.value, 0.001), reason: entry.key);
      c.clear();
      await t.pumpWidget(const SizedBox());
    }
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
