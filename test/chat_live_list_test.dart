import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/utilities/chat_live.dart';

Map row(String id, String lastId, {int unread = 0, String seen = '1'}) => {
      'conversation_id': id,
      'last_message': {'message_id': lastId},
      'unread_count': unread,
      'seen': seen,
    };

void main() {
  test('a tick that changes nothing rebuilds nothing', () {
    final current = <dynamic>[row('1', '10'), row('2', '20')];
    final changed = mergeConversations(current, [row('1', '10'), row('2', '20')]);
    expect(changed, 0);
    expect(current.length, 2);
  });

  test('only the row that moved is replaced, and it counts once', () {
    final current = <dynamic>[row('1', '10'), row('2', '20')];
    final changed = mergeConversations(current, [row('1', '10'), row('2', '21')]);
    expect(changed, 1);
    final moved = current.firstWhere((c) => '${c['conversation_id']}' == '2');
    expect(conversationMessageId(moved), '21');
  });

  test('an unread count change alone counts as a change', () {
    final current = <dynamic>[row('1', '10', unread: 0)];
    expect(mergeConversations(current, [row('1', '10', unread: 3)]), 1);
    expect(conversationUnread(current.first), 3);
  });

  test('a conversation already in the list is never added twice', () {
    final current = <dynamic>[row('1', '10')];
    mergeConversations(current, [row('1', '11')]);
    expect(current.length, 1);
    expect(conversationMessageId(current.first), '11');
  });

  test('a new conversation lands at the top', () {
    final current = <dynamic>[row('1', '10')];
    final changed = mergeConversations(current, [row('9', '99')]);
    expect(changed, 1);
    expect('${current.first['conversation_id']}', '9');
  });

  test('the poll carries the ids and counts the list already holds', () async {
    Map<String, dynamic>? sent;
    final live = PollingChatLive(api: (endpoint, {queryParameters}) async {
      sent = {'endpoint': endpoint, ...?queryParameters};
      return {
        'statusCode': 200,
        'body': {'data': [row('1', '12')]}
      };
    });
    final result = await live.list(
      newestIds: {'1': '11', '2': null},
      unread: {'1': 0, '2': 4},
    );
    expect(sent!['endpoint'], 'chat/conversations');
    expect(jsonDecode(sent!['last_ids'] as String)['1'], '11');
    expect(jsonDecode(sent!['unread'] as String)['2'], 4);
    expect(result.rows.length, 1);
    expect(result.ok, isTrue);
  });

  test('the thread ask sends the highest drawn id', () async {
    Map<String, dynamic>? sent;
    final live = PollingChatLive(api: (endpoint, {queryParameters}) async {
      sent = {'endpoint': endpoint, ...?queryParameters};
      return {
        'statusCode': 200,
        'body': {
          'data': {'messages': [], 'typing_name_list': ''}
        }
      };
    });
    final result = await live.thread(conversationId: '7', lastMessageId: '41');
    final data = result.data;
    expect(sent!['endpoint'], 'chat/messages');
    expect(sent!['conversation_id'], '7');
    expect(sent!['last_message_id'], '41');
    expect(data['messages'], isEmpty);
    expect(result.ok, isTrue);
  });

  test('a throttle doubles the wait and a clean answer resets it', () {
    const base = Duration(milliseconds: 700);
    var d = nextPollDelay(current: base, base: base, status: 429);
    expect(d, const Duration(milliseconds: 1400));
    d = nextPollDelay(current: d, base: base, status: 429);
    expect(d, const Duration(milliseconds: 2800));
    d = nextPollDelay(current: d, base: base, status: 200);
    expect(d, base, reason: 'one clean answer puts the poll back on its tick');
  });

  test('the wait is capped so a throttled client cannot drift forever', () {
    var d = const Duration(milliseconds: 700);
    for (var i = 0; i < 20; i++) {
      d = nextPollDelay(current: d, base: const Duration(milliseconds: 700), status: 429);
    }
    expect(d, const Duration(seconds: 30));
  });

  test('other failures leave the wait where it is', () {
    const base = Duration(milliseconds: 700);
    expect(nextPollDelay(current: base, base: base, status: 500), base);
  });
}
