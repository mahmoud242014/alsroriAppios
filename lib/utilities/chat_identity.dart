/// Speaking as a page, in one place.
///
/// The site names the same idea in three places: `as_page` in a request body, `page_id` on the row
/// it writes, and the page's own name and picture in the answer. The app reads and writes those
/// fields from here and nowhere else, so when the site's contract settles, the change is one edit
/// in this file rather than a hunt through every composer and list.
///
/// Nothing here invents a field. Each name below is one the site already uses; the day it says
/// otherwise, this is the file that changes.
library;

import 'functions.dart';
import 'managed_pages.dart';

/// The page a conversation row belongs to, as the site's own fields describe it.
///
/// A row may name the page by id, by name, or by neither. Neither means the row is the person's:
/// a conversation is never guessed into a page.
class ConversationPage {
  final String id;
  final String name;
  const ConversationPage(this.id, this.name);

  static const ConversationPage none = ConversationPage('', '');

  bool get isEmpty => id.isEmpty && name.isEmpty;

  /// Whether this row is [page]'s. The id decides when the site sends one; the name is the fallback
  /// for a row that carries only that.
  bool belongsTo(ManagedPage page) {
    if (id.isNotEmpty) return id == page.id;
    if (name.isNotEmpty) return name == page.name;
    return false;
  }
}

/// Reads the page a conversation row names, from the fields the site puts on it.
ConversationPage conversationPageOf(dynamic row) {
  if (row is! Map) return ConversationPage.none;
  final id = '${row['page_id'] ?? ''}'.trim();
  final name = '${row['page_name'] ?? row['page_title'] ?? ''}'.trim();
  return ConversationPage(id == '0' ? '' : id, name);
}

/// Where a message goes, and what it carries.
///
/// Two paths, one decision. A person's message goes to `chat/conversation` (a new thread) or
/// `chat/message` (one that exists) with `recipients`. A page's message goes to `chat/page` with
/// `page_id` and, when the thread exists, `conversation_id`. The site refuses `recipients: [page_id]`
/// outright, so the page's own route is not an alternative spelling: it is the only way.
class ChatSendRequest {
  final String path;
  final Map<String, dynamic> body;
  const ChatSendRequest(this.path, this.body);

  bool get createsConversation => path == 'chat/conversation';
  bool get isPage => path == 'chat/page';
}

ChatSendRequest chatSendFor({
  required String message,
  String photo = '',
  String video = '',
  String voiceNote = '',
  String asPageId = '',
  /* a member writing to a page: the page is the other party, not the identity */
  String pagePeerId = '',
  String conversationId = '',
  /* the ids as the site sent them: an int stays an int, because the array is what the site reads */
  List<Object?> recipients = const <Object?>[],
}) {
  if (asPageId.isNotEmpty) {
    /* the page's contract carries the page, the words and the thread - no recipients, and no
       as_page: the page in the path is the identity */
    return ChatSendRequest('chat/page', <String, dynamic>{
      'page_id': asPageId,
      'message': message,
      if (conversationId.isNotEmpty) 'conversation_id': conversationId,
    });
  }
  if (pagePeerId.isNotEmpty) {
    /* the member's own route: the site finds the conversation with this page, or opens it, and
       never makes a second thread for the same pair */
    return ChatSendRequest('chat/page/message', <String, dynamic>{
      'page_id': pagePeerId,
      'message': message,
      if (conversationId.isNotEmpty) 'conversation_id': conversationId,
    });
  }
  return ChatSendRequest(
    conversationId.isEmpty ? 'chat/conversation' : 'chat/message',
    <String, dynamic>{
      'message': message,
      if (photo.isNotEmpty) 'photo': photo,
      if (video.isNotEmpty) 'video': video,
      if (voiceNote.isNotEmpty) 'voice_note': voiceNote,
      if (conversationId.isNotEmpty) 'conversation_id': conversationId,
      if (conversationId.isEmpty && recipients.isNotEmpty) 'recipients': recipients,
    },
  );
}

/// A row of `GET /chat/page/conversations`, read into the shape the app's conversation row already
/// has. The page's inbox answers its own fields (`user_fullname`, `last_message` as a string,
/// `unread_count`), and the list draws one kind of row, so the reading happens here.
Map<String, dynamic> conversationRowFromPageApi(Map row, ManagedPage page) {
  final id = '${row['conversation_id'] ?? ''}'.trim();
  final fullname = '${row['user_fullname'] ?? ''}'.trim();
  final username = '${row['user_name'] ?? ''}'.trim();
  final name = fullname.isNotEmpty ? fullname : username;
  final picture = '${row['user_picture'] ?? ''}'.trim();
  /* the site answers `last_message` either as the words themselves or as an object carrying them,
     and it added a `preview` beside it. All three shapes are read, and the text is flattened before
     it is drawn: a page's inbox read `&lt;dir=ltr&gt;` and `STK-1` as characters otherwise. */
  final rawLast = row['last_message'];
  final fromObject = rawLast is Map
      ? '${rawLast['message'] ?? rawLast['message_decoded'] ?? rawLast['text'] ?? ''}'
      : '';
  final last = plainText(
      (rawLast is Map ? fromObject : '${rawLast ?? ''}').trim().isEmpty
          ? '${row['preview'] ?? ''}'
          : (rawLast is Map ? fromObject : '${rawLast ?? ''}'));
  final time = '${row['last_message_time'] ?? row['time'] ?? ''}'.trim();
  return <String, dynamic>{
    'conversation_id': id,
    'user_id': row['user_id'],
    'name': name,
    'user_name': username,
    'user_fullname': name,
    'picture': picture,
    'user_picture': picture,
    'seen': row['seen'] == true ? '1' : '0',
    'unread_count': row['unread_count'] ?? 0,
    'time': time,
    'last_message_id': '${row['last_message_id'] ?? ''}',
    'last_message': <String, dynamic>{
      'message_id': '${row['last_message_id'] ?? ''}',
      'message_decoded': last,
      'message_orginal_decoded': last,
      'time': time,
    },
    /* the page this row belongs to, carried to the thread so it opens on the page's own route */
    'page_id': page.id,
    'page_name': page.name,
    'page_picture': page.picture,
  };
}

/// A member's thread with a page, read into the shape the screen draws. The site answers
/// `conversation_id: null` and no messages when the thread does not exist yet, which is a new
/// conversation, not an error: the first word creates it.
Map<String, dynamic> pageThreadFromApi(dynamic data, ManagedPage page) {
  final body = data is Map ? data : const <String, dynamic>{};
  final messages = body['messages'];
  final id = '${body['conversation_id'] ?? ''}'.trim();
  return <String, dynamic>{
    'conversation_id': id == 'null' ? '' : id,
    'name': page.name,
    'user_fullname': page.name,
    'picture': page.picture,
    'user_picture': page.picture,
    /* the page this thread belongs to, so the composer sends on the member's page route */
    'page_peer_id': page.id,
    /* one member and one page: never a group */
    'multiple_recipients': false,
    /* the page routes answer newest first; the screen draws a thread oldest first, the way the
       ordinary chat route already answers. The order is normalised here, once, so the screen has
       one rule for every conversation it draws. */
    'messages': messages is List ? messages.reversed.toList() : const [],
    'has_more': body['has_more'] == true,
  };
}

/// Whether a message was written by the page rather than by a person.
///
/// The site marks it in whichever way the row was filled: a flag, a sender type, or the page's own
/// snapshot. The direction the bubble sits on is decided by who is reading it, which is a separate
/// question and belongs to the screen.
bool messageIsFromPage(dynamic message) {
  if (message is! Map) return false;
  if ('${message['sender_type'] ?? ''}' == 'page') return true;
  final flag = message['is_page'];
  if (flag == true || flag == 1 || '${flag ?? ''}'.toLowerCase() == 'true' || '${flag ?? ''}' == '1') {
    return true;
  }
  final id = '${message['page_id'] ?? ''}'.trim();
  if (id.isNotEmpty && id != '0') return true;
  return '${message['page_name'] ?? ''}'.trim().isNotEmpty;
}

/// A page thread's messages, each one signed with the name of whoever wrote it.
///
/// `chat/page/messages` carries `user_id` and `is_page` on every row and no name on either side, so
/// every bubble in a page's thread fell back to a generic word. The thread already knows both names:
/// the member it is with, and the page it is speaking as. This stamps them where the bubble reads.
List<Map<String, dynamic>> pageMessagesWithNames(
  List messages, {
  required String memberName,
  required String pageName,
}) {
  return messages.map((m) {
    final row = m is Map ? Map<String, dynamic>.from(m) : <String, dynamic>{};
    final wroteAsPage = row['is_page'] == true ||
        row['is_page'] == 1 ||
        '${row['is_page'] ?? ''}'.trim() == '1';
    final hasName = '${row['sender_name'] ?? ''}'.trim().isNotEmpty;
    if (wroteAsPage) {
      /* the page's own name wins over whatever else a row carries: one page, one name, everywhere
         in its inbox. A row naming something else made the same page appear under two names. */
      if (pageName.isNotEmpty) row['page_name'] = pageName;
    } else if (!hasName && memberName.isNotEmpty) {
      row['user_fullname'] = memberName;
    }
    return row;
  }).toList();
}
