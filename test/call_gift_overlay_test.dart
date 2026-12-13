import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/conversation/call_flow_screen.dart' show giftEventForCall;
import 'package:alsrori_app/widgets/gift_overlay.dart';

/// A gift sent during a call has to appear on the call surface. It never did: the sheet sent it
/// and nothing drew it.
void main() {
  test('the sent gift keeps the site\'s own art, name and sound', () {
    final e = giftEventForCall({
      'id': 7,
      'title': 'Lion',
      'image': 'uploads/gifts/lion.png',
      'media': 'uploads/gifts/lion.mp4',
      'media_type': 'video',
      'sound': 'roar.mp3',
    }, 'me');
    expect(e.giftId, '7');
    expect(e.name, 'Lion');
    expect(e.image, 'uploads/gifts/lion.png');
    expect(e.media, 'uploads/gifts/lion.mp4');
    expect(e.hasVideo, isTrue);
    expect(e.sound, 'roar.mp3');
    expect(e.from, 'me');
    expect(e.id.startsWith('call-'), isTrue, reason: 'the call has its own id space');
  });

  testWidgets('the overlay draws a gift the call surface is given', (tester) async {
    final controller = GiftOverlayController();
    addTearDown(controller.dispose);
    /* no network in a test: the art seam answers with a coloured box */
    final original = giftArtBuilder;
    giftArtBuilder = (url) => Container(key: const Key('test_gift_art'), width: 80, height: 80, color: Colors.red);
    addTearDown(() => giftArtBuilder = original);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: GiftOverlay(controller: controller, muted: true)),
    ));
    expect(find.byKey(const Key('test_gift_art')), findsNothing);

    controller.push(giftEventForCall({'id': 7, 'title': 'Lion', 'image': 'x.png'}, 'me'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const Key('test_gift_art')), findsOneWidget,
        reason: 'a sent gift is on the call surface, not only in the wallet');
  });
}
