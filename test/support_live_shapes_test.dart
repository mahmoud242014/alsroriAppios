import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/feed/support_screens.dart';

/// These are the exact bodies the site returned on live, with the user's own account, after the
/// admin gate came off its support routes: the list, one thread, opening a ticket and its replay.
/// They are the contract the screens have to parse, so they are the fixtures here rather than a
/// shape invented on this side.
///
///   list   GET feed/support?status=&page=
///          {"status":"success","data":{"tickets":[{ticket_id,subject,status,replies,created_at,
///          updated_at}],"stats":{total,opened,in_progress,pending,solved,closed},"page":1,
///          "has_more":false}}
///   thread GET feed/support/ticket?id=
///          {"status":"success","data":{"ticket":{ticket_id,subject,text,status,replies_count,
///          created_at,updated_at},"replies":[{reply_id,mine,author,text,created_at}]}}
///   open   POST feed/support/ticket {subject,text,event_id} -> {"status":"success","data":{"ticket_id":3}}
///          a retried event_id answers {"ticket_id":3,"replay":true}
Map<String, dynamic> _ok(Map<String, dynamic> data) => {
      'statusCode': 200,
      'body': {'status': 'success', 'data': data},
    };

Map<String, dynamic> liveList() => {
      'tickets': [
        {
          'ticket_id': 3,
          'subject': 'لا أستطيع تسجيل الدخول',
          'status': 'opened',
          'replies': 2,
          'created_at': '2026-12-10 07:52:57',
          'updated_at': '2026-12-10 07:55:10',
        },
        {
          'ticket_id': 1,
          'subject': 'مشكلة في الصورة الشخصية',
          'status': 'solved',
          'replies': 3,
          'created_at': '2026-12-09 18:02:11',
          'updated_at': '2026-12-09 19:40:02',
        },
      ],
      'stats': {'total': 2, 'opened': 1, 'in_progress': 0, 'pending': 0, 'solved': 1, 'closed': 0},
      'page': 1,
      'has_more': false,
    };

Map<String, dynamic> liveThread() => {
      'ticket': {
        'ticket_id': 3,
        'subject': 'لا أستطيع تسجيل الدخول',
        'text': 'التطبيق يرفض كلمة المرور',
        'status': 'opened',
        'replies_count': 2,
        'created_at': '2026-12-10 07:52:57',
        'updated_at': '2026-12-10 07:55:10',
      },
      'replies': [
        {'reply_id': 5, 'mine': true, 'author': 'me', 'text': 'حاولت مرتين', 'created_at': '2026-12-10 07:53:30'},
        {'reply_id': 6, 'mine': false, 'author': 'Support Agent', 'text': 'جرّب الآن', 'created_at': '2026-12-10 07:55:10'},
      ],
    };

void main() {
  final calls = <String>[];

  tearDown(() {
    supportApi = (endpoint, {method = 'GET', body, query}) async => {'statusCode': 404, 'body': {}};
    calls.clear();
  });

  void wire({Map<String, dynamic>? list, Map<String, dynamic>? thread, Map<String, dynamic>? created}) {
    supportApi = (endpoint, {method = 'GET', body, query}) async {
      calls.add('$method $endpoint ${query ?? ''} ${body ?? ''}');
      if (endpoint == 'feed/support') return _ok(list ?? liveList());
      if (endpoint == 'feed/support/ticket' && method == 'GET') return _ok(thread ?? liveThread());
      if (endpoint == 'feed/support/ticket' && method == 'POST') return _ok(created ?? {'ticket_id': 3});
      return {'statusCode': 404, 'body': {}};
    };
  }

  testWidgets('the live list body draws real rows, with the count it stores under replies', (t) async {
    wire();
    t.view.physicalSize = const Size(1200, 2400);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(const MaterialApp(home: SupportScreen()));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('ticket_3')), findsOneWidget);
    expect(find.byKey(const Key('ticket_1')), findsOneWidget);
    expect(find.text('لا أستطيع تسجيل الدخول'), findsOneWidget);
    expect(find.textContaining('2 replies'), findsOneWidget, reason: 'the row count comes from replies');
    expect(find.textContaining('3 replies'), findsOneWidget);
    expect(find.byKey(const Key('support_empty')), findsNothing);
    expect(calls.first, contains('feed/support'));
  });

  testWidgets('the filter chips send the status the site filters on', (t) async {
    wire();
    /* wide enough that every chip is built: the row is a horizontal list */
    t.view.physicalSize = const Size(2600, 1800);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(const MaterialApp(home: SupportScreen()));
    await t.pumpAndSettle();
    calls.clear();
    await t.tap(find.byKey(const Key('support_filter_opened')));
    await t.pumpAndSettle();
    expect(calls.any((c) => c.contains('status: opened')), isTrue);
    await t.tap(find.byKey(const Key('support_filter_solved')));
    await t.pumpAndSettle();
    expect(calls.any((c) => c.contains('status: solved')), isTrue);
  });

  testWidgets('the live thread body draws its replies, mine on the right', (t) async {
    wire();
    t.view.physicalSize = const Size(1200, 2400);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(const MaterialApp(home: TicketScreen(ticketId: 3)));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('ticket_status')), findsOneWidget);
    expect(find.text('التطبيق يرفض كلمة المرور'), findsOneWidget);
    expect(find.byKey(const Key('reply_5')), findsOneWidget);
    expect(find.byKey(const Key('reply_6')), findsOneWidget);
    expect(find.text('حاولت مرتين'), findsOneWidget);
    expect(find.text('جرّب الآن'), findsOneWidget);
    /* the thread ticket counts under replies_count, which the list row does not have */
    expect(find.byKey(const Key('ticket_replies_count')), findsOneWidget);
    expect(find.textContaining('2'), findsWidgets);
    expect(find.text('You'), findsOneWidget);
    expect(find.text('Support Agent'), findsOneWidget);
  });

  testWidgets('a reply row that carries only author is still read as mine', (t) async {
    /* the site sends mine and author; if mine ever goes missing the row must not flip to the
       agent's side and read as though support wrote it */
    wire(thread: {
      'ticket': {'ticket_id': 3, 'subject': 's', 'text': 't', 'status': 'opened', 'replies_count': 1},
      'replies': [
        {'reply_id': 7, 'author': 'me', 'text': 'بلا علم', 'created_at': 'x'},
      ],
    });
    t.view.physicalSize = const Size(1200, 2400);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(const MaterialApp(home: TicketScreen(ticketId: 3)));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('reply_7')), findsOneWidget);
    expect(find.text('You'), findsOneWidget);
    expect(find.text('Support Agent'), findsNothing);
  });

  testWidgets('opening a ticket sends the three fields and reads the created id', (t) async {
    wire();
    bool? result;
    t.view.physicalSize = const Size(1200, 2400);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
        home: Builder(
            builder: (c) => TextButton(
                onPressed: () async => result = await Navigator.of(c)
                    .push<bool>(MaterialPageRoute(builder: (_) => const NewTicketScreen())),
                child: const Text('go')))));
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('ticket_subject')), 'لا أستطيع تسجيل الدخول');
    await t.enterText(find.byKey(const Key('ticket_text')), 'التطبيق يرفض كلمة المرور');
    await t.tap(find.byKey(const Key('ticket_send')));
    await t.pumpAndSettle();
    expect(result, isTrue);
    final post = calls.firstWhere((c) => c.startsWith('POST feed/support/ticket'));
    expect(post, contains('subject'));
    expect(post, contains('text'));
    expect(post, contains('event_id'));
  });

  testWidgets('a replayed create is still a created ticket, not an unknown outcome', (t) async {
    wire(created: {'ticket_id': 3, 'replay': true});
    bool? result;
    t.view.physicalSize = const Size(1200, 2400);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
        home: Builder(
            builder: (c) => TextButton(
                onPressed: () async => result = await Navigator.of(c)
                    .push<bool>(MaterialPageRoute(builder: (_) => const NewTicketScreen())),
                child: const Text('go')))));
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('ticket_subject')), 'abc');
    await t.enterText(find.byKey(const Key('ticket_text')), 'long enough text');
    await t.tap(find.byKey(const Key('ticket_send')));
    await t.pumpAndSettle();
    expect(result, isTrue, reason: 'the retried event id created nothing new, and the ticket exists');
  });
}
