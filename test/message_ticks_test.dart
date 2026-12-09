import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/widgets/message_ticks.dart';

void main() {
  group('the tick state a message carries', () {
    test('a message nothing is known about counts as sent', () {
      expect(messageTickStateOf({}), MessageTickState.sent);
      expect(messageTickStateOf({'message_id': '7', 'time': 'now'}),
          MessageTickState.sent);
    });

    test('a status word wins over the flags', () {
      expect(messageTickStateOf({'status': 'delivered'}),
          MessageTickState.delivered);
      expect(messageTickStateOf({'status': 'read'}), MessageTickState.read);
      expect(messageTickStateOf({'status': 'seen'}), MessageTickState.read);
      expect(messageTickStateOf({'status': 'SENT'}), MessageTickState.sent);
    });

    test('a seen or read flag counts as read, in the shapes a server sends', () {
      expect(messageTickStateOf({'seen': '1'}), MessageTickState.read);
      expect(messageTickStateOf({'seen': 1}), MessageTickState.read);
      expect(messageTickStateOf({'seen': true}), MessageTickState.read);
      expect(messageTickStateOf({'is_read': '1'}), MessageTickState.read);
      expect(messageTickStateOf({'seen_at': '2026-12-09 11:00:00'}),
          MessageTickState.read);
    });

    test('a delivered flag counts as delivered', () {
      expect(messageTickStateOf({'delivered': '1'}),
          MessageTickState.delivered);
      expect(messageTickStateOf({'is_delivered': true}),
          MessageTickState.delivered);
      expect(messageTickStateOf({'delivered_at': '2026-12-09 10:59:00'}),
          MessageTickState.delivered);
    });

    test('read beats delivered when both are set', () {
      expect(messageTickStateOf({'delivered': '1', 'seen': '1'}),
          MessageTickState.read);
    });

    test('the thread seen the app already has turns my messages read', () {
      expect(messageTickStateOf({}, threadSeen: true), MessageTickState.read);
    });

    test('an explicit status still wins over the thread seen', () {
      expect(messageTickStateOf({'status': 'sent'}, threadSeen: true),
          MessageTickState.sent);
      expect(messageTickStateOf({'delivered': '1'}, threadSeen: true),
          MessageTickState.delivered);
    });

    test('the other person never gets ticks on their own message', () {
      expect(messageTickStateOf({'seen': '1'}, mine: false),
          MessageTickState.sent);
    });
  });

  group('the site contract: counts decide the tick', () {
    test('one recipient, read, is two blue ticks', () {
      expect(
          messageTickStateOf({
            'status': 'read',
            'status_total': 1,
            'status_delivered_count': 1,
            'status_read_count': 1,
          }),
          MessageTickState.read);
    });

    test('one recipient, delivered but not read, is two grey ticks', () {
      expect(
          messageTickStateOf({
            'status': 'delivered',
            'status_total': 1,
            'status_delivered_count': 1,
            'status_read_count': 0,
          }),
          MessageTickState.delivered);
    });

    test('a group needs everyone for two ticks', () {
      /* delivered to both, read by one: still grey */
      expect(
          messageTickStateOf({
            'status_total': 3,
            'status_delivered_count': 3,
            'status_read_count': 1,
          }),
          MessageTickState.delivered);
      /* only one of two others has it: one tick */
      expect(
          messageTickStateOf({
            'status_total': 2,
            'status_delivered_count': 1,
            'status_read_count': 0,
          }),
          MessageTickState.sent);
      /* everyone read it: blue */
      expect(
          messageTickStateOf({
            'status_total': 3,
            'status_delivered_count': 3,
            'status_read_count': 3,
          }),
          MessageTickState.read);
    });

    test('the receipts row shape is read the same way', () {
      expect(
          messageTickStateOf(
              {'status': 'read', 'total': '2', 'delivered': 2, 'read': 2}),
          MessageTickState.read);
      expect(
          messageTickStateOf(
              {'status': 'delivered', 'total': 2, 'delivered': 2, 'read': 1}),
          MessageTickState.delivered);
    });

    test('counts win over a stale status word', () {
      expect(
          messageTickStateOf({
            'status': 'sent',
            'status_total': 1,
            'status_delivered_count': 1,
            'status_read_count': 1,
          }),
          MessageTickState.read);
    });
  });

  group('merging a receipts answer', () {
    test('a row moves the message forward', () {
      final m = <dynamic, dynamic>{'message_id': '9'};
      final changed = applyReceiptRow(
          m, {'status': 'delivered', 'total': 1, 'delivered': 1, 'read': 0});
      expect(changed, isTrue);
      expect(messageTickStateOf(Map<String, dynamic>.from(m)),
          MessageTickState.delivered);
    });

    test('a late row never lowers the status', () {
      final m = <dynamic, dynamic>{
        'message_id': '9',
        'status': 'read',
        'status_total': 1,
        'status_delivered_count': 1,
        'status_read_count': 1,
      };
      applyReceiptRow(
          m, {'status': 'delivered', 'total': 1, 'delivered': 1, 'read': 0});
      expect(messageTickStateOf(Map<String, dynamic>.from(m)),
          MessageTickState.read);
    });

    test('an unchanged row reports no change', () {
      final m = <dynamic, dynamic>{
        'message_id': '9',
        'status': 'delivered',
        'status_total': 1,
        'status_delivered_count': 1,
        'status_read_count': 0,
      };
      expect(
          applyReceiptRow(
              m, {'status': 'delivered', 'total': 1, 'delivered': 1, 'read': 0}),
          isFalse);
    });
  });

  group('the ticks themselves', () {
    Future<void> pump(WidgetTester t, MessageTickState state) async {
      await t.pumpWidget(MaterialApp(
        home: Scaffold(body: Center(child: MessageTicks(state: state))),
      ));
    }

    testWidgets('sent draws one tick in grey', (t) async {
      await pump(t, MessageTickState.sent);
      expect(find.byKey(const Key('tick_sent')), findsOneWidget);
      expect(find.byKey(const Key('tick_read')), findsNothing);
      final icon = t.widget<Icon>(find.byKey(const Key('tick_sent')));
      expect(icon.color, kMessageTickGrey);
    });

    testWidgets('delivered draws two grey ticks', (t) async {
      await pump(t, MessageTickState.delivered);
      expect(find.byKey(const Key('tick_delivered')), findsOneWidget);
      final icon = t.widget<Icon>(find.byKey(const Key('tick_delivered')));
      expect(icon.color, kMessageTickGrey);
      expect(icon.icon, Icons.done_all);
    });

    testWidgets('a group thread shows read of total until everyone reads', (t) async {
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Center(
                child: MessageTicks(
                    state: MessageTickState.delivered,
                    counts: const MessageReceiptCounts(3, 3, 1)))),
      ));
      expect(find.byKey(const Key('tick_counts')), findsOneWidget);
      expect(find.text('1/3'), findsOneWidget);
    });

    testWidgets('a one-to-one thread shows no count', (t) async {
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Center(
                child: MessageTicks(
                    state: MessageTickState.delivered,
                    counts: const MessageReceiptCounts(1, 1, 0)))),
      ));
      expect(find.byKey(const Key('tick_counts')), findsNothing);
    });

    testWidgets('read draws two blue ticks', (t) async {
      await pump(t, MessageTickState.read);
      expect(find.byKey(const Key('tick_read')), findsOneWidget);
      final icon = t.widget<Icon>(find.byKey(const Key('tick_read')));
      expect(icon.color, kMessageTickBlue);
      expect(icon.icon, Icons.done_all);
    });
  });
}
