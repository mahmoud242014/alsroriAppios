/// The one seam between the chat screens and however live updates arrive.
///
/// Today that is a poll: the thread asks every 0.7s and the conversation list every second, both
/// from the same endpoints the site uses. When the realtime server on live.alsrori.com lands, a
/// push client implements this interface and is assigned to [chatLive]; no screen changes.
library;

import 'dart:convert';

import 'functions.dart';

typedef ChatLiveApi = Future<Map<String, dynamic>> Function(String endpoint,
    {Map<String, dynamic>? queryParameters});

/// What one thread asks for: everything newer than the highest id it has drawn.
abstract class ChatLive {
  /// New messages, the typing names and the seen names, from [lastMessageId] on.
  Future<Map<String, dynamic>> thread({
    required String conversationId,
    String? lastMessageId,
  });

  /// The conversation rows that changed since the caller last saw them.
  ///
  /// [newestIds] is the highest message id the list is holding per conversation, and [unread] the
  /// unread count it is showing; a row whose message id and count both match comes back untouched
  /// or not at all, so the list redraws a row or two instead of the whole list.
  Future<List> list({
    required Map<String, String?> newestIds,
    required Map<String, int> unread,
  });
}

/// The polling implementation, on the site's own endpoints.
class PollingChatLive implements ChatLive {
  PollingChatLive({ChatLiveApi? api}) : _api = api;

  final ChatLiveApi? _api;

  @override
  Future<Map<String, dynamic>> thread({
    required String conversationId,
    String? lastMessageId,
  }) async {
    final api = _api;
    final response = api != null
        ? await api('chat/messages', queryParameters: {
            'conversation_id': conversationId,
            if (lastMessageId != null) 'last_message_id': lastMessageId,
          })
        : await _defaultApi('chat/messages', queryParameters: {
            'conversation_id': conversationId,
            if (lastMessageId != null) 'last_message_id': lastMessageId,
          });
    final data = response['body'] is Map ? response['body']['data'] : null;
    return data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{};
  }

  @override
  Future<List> list({
    required Map<String, String?> newestIds,
    required Map<String, int> unread,
  }) async {
    final query = <String, dynamic>{
      'offset': '0',
      /* the ids and counts the list already holds: the server can answer with only the rows
         that moved, and an older server simply ignores them and sends the page again */
      'last_ids': jsonEncode(newestIds),
      'unread': jsonEncode(unread),
    };
    final api = _api;
    final response = api != null
        ? await api('chat/conversations', queryParameters: query)
        : await _defaultApi('chat/conversations', queryParameters: query);
    final data = response['body'] is Map ? response['body']['data'] : null;
    return data is List ? data : const [];
  }

  static Future<Map<String, dynamic>> _defaultApi(String endpoint,
          {Map<String, dynamic>? queryParameters}) =>
      sendAPIRequest(endpoint, queryParameters: queryParameters);
}

/// Assigned once at start-up. A push client replaces it without a screen noticing.
ChatLive chatLive = PollingChatLive();

/// The message id a conversation row is holding, as text.
String? conversationMessageId(dynamic row) {
  if (row is! Map) return null;
  final last = row['last_message'];
  final id = last is Map ? last['message_id'] : row['last_message_id'];
  final text = id == null ? '' : '$id'.trim();
  return text.isEmpty || text == 'null' ? null : text;
}

/// How many unread the row is showing, from whichever field the site sent.
int conversationUnread(dynamic row) {
  if (row is! Map) return 0;
  for (final key in const ['unread_count', 'unread_messages', 'messages_unread']) {
    final v = row[key];
    if (v is int) return v;
    if (v != null) {
      final parsed = int.tryParse('$v'.trim());
      if (parsed != null) return parsed;
    }
  }
  return 0;
}

/// True when two rows of the same conversation would draw the same thing.
bool sameConversationRow(dynamic a, dynamic b) =>
    conversationMessageId(a) == conversationMessageId(b) &&
    conversationUnread(a) == conversationUnread(b) &&
    '${(a is Map ? a['seen'] : null)}' == '${(b is Map ? b['seen'] : null)}';

/// Merges the rows the poll returned into the list already on screen.
///
/// A row is replaced in place when it changed, inserted at the top when it is new, and left alone
/// when it matches what is drawn, so a tick that changes nothing rebuilds nothing. A conversation
/// id already in the list is never added twice. Returns how many rows changed.
int mergeConversations(List<dynamic> current, List<dynamic> incoming) {
  var changed = 0;
  for (final row in incoming) {
    if (row is! Map) continue;
    final id = '${row['conversation_id'] ?? ''}'.trim();
    if (id.isEmpty) continue;
    var index = -1;
    for (var i = 0; i < current.length; i++) {
      final existing = current[i];
      if (existing is Map && '${existing['conversation_id']}'.trim() == id) {
        index = i;
        break;
      }
    }
    if (index < 0) {
      current.insert(0, row);
      changed++;
      continue;
    }
    if (sameConversationRow(current[index], row)) continue;
    current[index] = row;
    changed++;
  }
  if (changed > 0) {
    /* newest first, by message id when both sides have one: a row that moved to the top has to
       move on screen too, and the server's own order is the same order */
    current.sort((a, b) {
      final ia = int.tryParse(conversationMessageId(a) ?? '');
      final ib = int.tryParse(conversationMessageId(b) ?? '');
      if (ia == null || ib == null) return 0;
      return ib.compareTo(ia);
    });
  }
  return changed;
}
