import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/chats/components/conversation_item.dart';
import 'package:alsrori_app/widgets/message_ticks.dart';

/// The chat list row carries the last message's own receipt state, exactly as the site's row does:
/// one check for sent, two for delivered, two blue for read, and nothing at all when the other
/// person wrote the last message, because the site does not annotate that row.
Map<String, dynamic> row({Map<String, dynamic>? last}) => {
      'conversation_id': 7,
      'name': 'سارة',
      'picture': '',
      'seen': true,
      'unread_messages': 0,
      'time': '2026-12-13 12:00:00',
      'last_message': last ??
          {
            'user_id': 1,
            'message_orginal_decoded': 'مرحبا',
            'image': '',
            'video': '',
            'voice_note': '',
            'time': '2026-12-13 12:00:00',
          },
    };

Widget host(Map<String, dynamic> c) => MaterialApp(
      home: Scaffold(body: ConversationItem(conversation: c)),
    );

void main() {
  testWidgets('no tick when the other person wrote the last message', (t) async {
    await t.pumpWidget(host(row()));
    await t.pump();
    expect(find.byKey(const Key('tick_sent')), findsNothing);
    expect(find.byKey(const Key('tick_delivered')), findsNothing);
    expect(find.byKey(const Key('tick_read')), findsNothing);
  });

  testWidgets('the three states draw their own tick', (t) async {
    for (final entry in {
      'sent': const Key('tick_sent'),
      'delivered': const Key('tick_delivered'),
      'read': const Key('tick_read'),
    }.entries) {
      await t.pumpWidget(host(row(last: {
        'user_id': 1,
        'message_orginal_decoded': 'مرحبا',
        'image': '',
        'video': '',
        'voice_note': '',
        'status': entry.key,
      })));
      await t.pump();
      expect(find.byKey(entry.value), findsOneWidget, reason: entry.key);
      await t.pumpWidget(const SizedBox());
    }
  });

  testWidgets('a group row shows read of total before it is read', (t) async {
    await t.pumpWidget(host(row(last: {
      'user_id': 1,
      'message_orginal_decoded': 'مرحبا',
      'image': '',
      'video': '',
      'voice_note': '',
      'status': 'delivered',
      'status_total': 5,
      'status_delivered_count': 3,
      'status_read_count': 2,
    })));
    await t.pump();
    expect(find.byKey(const Key('tick_counts')), findsOneWidget);
    expect(find.text('2/5'), findsOneWidget);
    /* the thread's own rule: until every member has it, the tick is the sent one, and the count
       beside it says how many have read it */
    expect(find.byKey(const Key('tick_sent')), findsOneWidget);
  });
}
