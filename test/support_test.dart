import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/screens/feed/support_screens.dart';

Map<String, dynamic> ok(Map d) => {'statusCode': 200, 'body': {'status': 'success', 'data': d}};

void main() {
  testWidgets('list, filter, detail, reply: unknown keeps event id, 400 shows site text', (t) async {
    final calls = <String>[];
    final replyIds = <String>[];
    var mode = 'unknown';
    supportApi = (endpoint, {method = 'GET', body, query}) async {
      calls.add('$method $endpoint ${query ?? ''}');
      if (endpoint == 'feed/support') {
        return ok({
          'tickets': [
            {'ticket_id': 4, 'subject': 'Login help', 'status': 'opened', 'replies': 1, 'created_at': 'x', 'updated_at': 'x'}
          ],
          'stats': {'total': 1, 'opened': 1, 'in_progress': 0, 'pending': 0, 'solved': 0, 'closed': 0},
          'page': 1,
          'has_more': false
        });
      }
      if (endpoint == 'feed/support/ticket' && method == 'GET') {
        return ok({
          'ticket': {'ticket_id': 4, 'subject': 'Login help', 'text': 'cannot sign in', 'status': 'opened', 'replies_count': 1},
          'replies': [
            {'reply_id': 9, 'mine': false, 'author': 'Support Agent', 'text': 'try again', 'created_at': 'x'}
          ]
        });
      }
      if (endpoint == 'feed/support/reply') {
        replyIds.add('${body!['event_id']}|${body['text']}');
        if (mode == 'unknown') return {'statusCode': 500, 'body': {}};
        if (mode == '400') return {'statusCode': 400, 'body': {'status': 'error', 'message': 'التذكرة مغلقة'}};
        if (mode == 'english') return {'statusCode': 404, 'body': {'status': 'error', 'message': 'Please use the website for the support center'}};
        return ok({'ticket_id': 4, 'reply_id': 10});
      }
      return {'statusCode': 404, 'body': {}};
    };
    t.view.physicalSize = const Size(2600, 1800);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(const MaterialApp(home: SupportScreen()));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('ticket_4')), findsOneWidget);
    await t.tap(find.byKey(const Key('support_filter_solved')));
    await t.pumpAndSettle();
    expect(calls.any((c) => c.contains('status: solved')), isTrue);
    await t.tap(find.byKey(const Key('ticket_4')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('reply_9')), findsOneWidget);
    /* too short: nothing sent */
    await t.enterText(find.byKey(const Key('reply_text')), 'short');
    await t.tap(find.byKey(const Key('reply_send')));
    await t.pumpAndSettle();
    expect(replyIds, isEmpty);
    /* unknown outcome: text kept, no auto resend, retry reuses the id */
    await t.enterText(find.byKey(const Key('reply_text')), 'still cannot sign in');
    await t.tap(find.byKey(const Key('reply_send')));
    await t.pumpAndSettle();
    expect(replyIds.length, 1);
    expect(find.byKey(const Key('reply_msg')), findsOneWidget);
    expect(find.text('still cannot sign in'), findsOneWidget);
    await t.tap(find.byKey(const Key('reply_send')));
    await t.pumpAndSettle();
    expect(replyIds.length, 2);
    expect(replyIds[1], replyIds[0]);
    /* a 400 shows the site message and the next send gets a new id */
    mode = '400';
    await t.tap(find.byKey(const Key('reply_send')));
    await t.pumpAndSettle();
    expect(find.text('التذكرة مغلقة'), findsOneWidget,
        reason: 'an Arabic message from the site is shown as it is');
    mode = 'ok';
    await t.tap(find.byKey(const Key('reply_send')));
    await t.pumpAndSettle();
    expect(replyIds.length, 4);
    expect(replyIds[3].split('|')[0] == replyIds[2].split('|')[0], isFalse);
  });

  testWidgets('an English server message never reaches an Arabic screen', (t) async {
    supportApi = (endpoint, {method = 'GET', body, query}) async => {
          'statusCode': 404,
          'body': {
            'status': 'error',
            'message': 'Please use the website for the support center'
          }
        };
    await t.pumpWidget(const MaterialApp(home: SupportScreen()));
    await t.pumpAndSettle();
    expect(find.textContaining('Please use the website'), findsNothing);
    expect(find.byKey(const Key('support_error')), findsOneWidget);
    expect(find.byKey(const Key('support_retry')), findsOneWidget,
        reason: 'the retry stays, and now it can only repeat a message that is readable');
  });

  testWidgets('new ticket: validation, success pops true', (t) async {
    var posted = 0;
    supportApi = (endpoint, {method = 'GET', body, query}) async {
      posted++;
      return ok({'ticket_id': 7});
    };
    bool? result;
    await t.pumpWidget(MaterialApp(home: Builder(builder: (c) => TextButton(onPressed: () async => result = await Navigator.of(c).push<bool>(MaterialPageRoute(builder: (_) => const NewTicketScreen())), child: const Text('go')))));
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('ticket_subject')), 'ab');
    await t.enterText(find.byKey(const Key('ticket_text')), 'long enough text');
    await t.tap(find.byKey(const Key('ticket_send')));
    await t.pumpAndSettle();
    expect(posted, 0);
    await t.enterText(find.byKey(const Key('ticket_subject')), 'abc');
    await t.tap(find.byKey(const Key('ticket_send')));
    await t.pumpAndSettle();
    expect(posted, 1);
    expect(result, true);
  });

  testWidgets('a ticket the site creates with data null still counts as created', (t) async {
    /* The site answers a write with status success and may put nothing in data. Reading that as
       an unknown outcome would tell him the ticket he just opened was not created. */
    var posted = 0;
    supportApi = (endpoint, {method = 'GET', body, query}) async {
      posted++;
      return {
        'statusCode': 200,
        'body': {'status': 'success', 'data': null}
      };
    };
    bool? result;
    await t.pumpWidget(MaterialApp(
        home: Builder(
            builder: (c) => TextButton(
                onPressed: () async => result = await Navigator.of(c).push<bool>(
                    MaterialPageRoute(builder: (_) => const NewTicketScreen())),
                child: const Text('go')))));
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('ticket_subject')), 'abc');
    await t.enterText(find.byKey(const Key('ticket_text')), 'long enough text');
    await t.tap(find.byKey(const Key('ticket_send')));
    await t.pumpAndSettle();
    expect(posted, 1);
    expect(result, true);
  });
}
