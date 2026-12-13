import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/live_gifts.dart';

/// The gift's look is the admin gifts page's own row, read the same way the site reads it.
void main() {
  test('the size the admin picked becomes the scale the stylesheet uses', () {
    expect(const GiftLook(size: 'small').zoom, 0.55);
    expect(const GiftLook(size: 'medium').zoom, 0.78);
    expect(const GiftLook(size: 'large').zoom, 1.12);
    expect(const GiftLook(size: 'xlarge').zoom, 1.45);
    expect(const GiftLook(size: 'auto').zoom, 1.0);
    expect(const GiftLook(size: 'nonsense').zoom, 1.0, reason: 'an unknown size draws as it always did');
  });

  test('a row with no settings keeps the room\'s own behaviour', () {
    const look = GiftLook();
    expect(look.enterFrom, 'side');
    expect(look.exitTo, 'side');
    expect(look.seconds, 4);
    expect(look.plainEntry, isTrue);
    expect(look.plainExit, isTrue);
  });

  test('seconds are read, zero means four, and the range is clamped like the site', () {
    expect(GiftLook.from({'seconds': 9}).seconds, 9);
    expect(GiftLook.from({'seconds': 0}).seconds, 4);
    expect(GiftLook.from({'seconds': -3}).seconds, 4);
    expect(GiftLook.from({'seconds': 900}).seconds, 60);
  });

  test('a gift event reads the row and the admin settings by gift id', () {
    final looks = {
      '7': const GiftLook(size: 'xlarge', enterFrom: 'top', exitTo: 'centre', seconds: 6),
    };
    final e = LiveGiftEvent.fromPoll({
      'id': 21,
      'gift_id': 7,
      'from': 'سارة',
      'name': 'اسد',
      'media': 'https://cdn.example/art.webp',
      'media_type': 'webp',
      'sound': 'bell.mp3',
    }, settings: looks);
    expect(e.id, '21');
    expect(e.look.size, 'xlarge');
    expect(e.look.enterFrom, 'top');
    expect(e.look.exitTo, 'centre');
    expect(e.look.seconds, 6);
    expect(e.art, 'https://cdn.example/art.webp');
    expect(e.hasVideo, isFalse);
    expect(e.line, 'سارة أرسل gift'.replaceAll('gift', 'هدية اسد'));
  });

  test('a row that carries its own size and directions wins, as it does on the site', () {
    final looks = {'7': const GiftLook(size: 'small', enterFrom: 'left', exitTo: 'right')};
    final e = LiveGiftEvent.fromPoll({
      'id': 1,
      'gift_id': 7,
      'display_size': 'large',
      'enter_from': 'bottom',
      'exit_to': 'top',
      'seconds': 2,
    }, settings: looks);
    expect(e.look.size, 'large');
    expect(e.look.enterFrom, 'bottom');
    expect(e.look.exitTo, 'top');
    expect(e.look.seconds, 2);
  });

  test('the sentence under the gift names the sender and the gift', () {
    expect(const LiveGiftEvent(id: '1', giftId: '7', from: 'سارة', name: 'اسد').line,
        'سارة أرسل هدية اسد');
    expect(const LiveGiftEvent(id: '1', giftId: '7', name: 'اسد').line, 'هدية اسد');
    expect(const LiveGiftEvent(id: '1', giftId: '7').line, '');
  });

  test('a bare sound name resolves against the site\'s sounds folder', () {
    expect(resolveGiftSound('bell.mp3'), 'https://alsrori.com/includes/assets/sounds/bell.mp3');
    expect(resolveGiftSound('bell'), 'https://alsrori.com/includes/assets/sounds/bell.mp3');
    expect(resolveGiftSound('/includes/assets/sounds/x.mp3'),
        'https://alsrori.com/includes/assets/sounds/x.mp3');
    expect(resolveGiftSound('https://cdn.example/a.mp3'), 'https://cdn.example/a.mp3');
    expect(resolveGiftSound(''), 'https://alsrori.com/includes/assets/sounds/notification.mp3');
  });
}
