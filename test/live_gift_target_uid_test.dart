import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/live_gift_send.dart';

/* The battle counts what a side's gifts were worth, so a gift has to reach the side the person
   picked. The site reads `target_uid`; a gift with no target is credited to the host, which is the
   behaviour to keep when no side is picked. */
void main() {
  test('a gift aimed at a side carries that side uid', () async {
    late Map<String, dynamic> sent;
    final sender = LiveGiftSender(
      postId: '367',
      giftId: '1',
      targetUid: '502',
      eventId: 'ev-1',
      transport: (path, b) async {
        sent = b;
        return {
          'statusCode': 200,
          'body': {'status': 'success', 'data': {'ok': true}}
        };
      },
      wallet: () async => (raw: 250.0, text: '250.00'),
    );
    await sender.send();
    expect(sent['target_uid'], '502');
    expect(sent['gift_id'], '1');
    expect(sent['post_id'], '367');
  });

  test('a gift with no side picked carries no target, and the site credits the host', () async {
    late Map<String, dynamic> sent;
    final sender = LiveGiftSender(
      postId: '367',
      giftId: '1',
      eventId: 'ev-2',
      transport: (path, b) async {
        sent = b;
        return {
          'statusCode': 200,
          'body': {'status': 'success', 'data': {'ok': true}}
        };
      },
      wallet: () async => (raw: 250.0, text: '250.00'),
    );
    await sender.send();
    expect(sent.containsKey('target_uid'), isFalse);
  });
}
