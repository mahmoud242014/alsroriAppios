import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/chat_identity.dart';
import 'package:alsrori_app/utilities/managed_pages.dart';

/// The site's page fields, read and written in one place: these tests are the place's contract.
/// When the site answers with a different shape, the failing test is here, not on a phone.
const _page = ManagedPage(id: '12', name: 'Alsrori', picture: '');

void main() {
  group('reading the page a conversation row names', () {
    test('the id is what decides when the row has one', () {
      final row = conversationPageOf({'page_id': '12', 'page_name': 'Alsrori'});
      expect(row.id, '12');
      expect(row.belongsTo(_page), isTrue);
      expect(conversationPageOf({'page_id': '13'}).belongsTo(_page), isFalse,
          reason: 'another page is another page, whatever its name');
    });

    test('the name carries a row that has no id', () {
      expect(conversationPageOf({'page_name': 'Alsrori'}).belongsTo(_page), isTrue);
      expect(conversationPageOf({'page_title': 'Alsrori'}).belongsTo(_page), isTrue);
      expect(conversationPageOf({'page_name': 'Someone else'}).belongsTo(_page), isFalse);
    });

    test('a row that names no page is the person\'s', () {
      expect(conversationPageOf({'name': 'عمر'}).isEmpty, isTrue);
      expect(conversationPageOf({'name': 'عمر'}).belongsTo(_page), isFalse);
      expect(conversationPageOf({'page_id': '0', 'page_name': ''}).isEmpty, isTrue,
          reason: 'a zero id is the site saying there is no page here');
      expect(conversationPageOf(null).isEmpty, isTrue);
      expect(conversationPageOf('not a row').isEmpty, isTrue);
    });
  });

  group('building the body of a message', () {
    test('a page speaks on its own route, with page_id and no recipients', () {
      final req = chatSendFor(message: 'أهلاً', asPageId: '12', conversationId: '71');
      expect(req.path, 'chat/page');
      expect(req.isPage, isTrue);
      expect(req.body['page_id'], '12');
      expect(req.body['conversation_id'], '71');
      expect(req.body.containsKey('recipients'), isFalse,
          reason: 'the site refuses a page id in recipients outright');
      expect(req.body.containsKey('as_page'), isFalse,
          reason: 'the page in the path is the identity');
    });

    test('a page starting a thread sends no conversation_id', () {
      final req = chatSendFor(message: 'أهلاً', asPageId: '12');
      expect(req.path, 'chat/page');
      expect(req.body.containsKey('conversation_id'), isFalse);
    });

    test('a person sends to a new thread or an existing one, with recipients', () {
      final fresh = chatSendFor(message: 'أهلاً', recipients: <Object?>[7, 9]);
      expect(fresh.path, 'chat/conversation');
      expect(fresh.createsConversation, isTrue);
      expect(fresh.body['recipients'], <Object?>[7, 9]);
      final reply = chatSendFor(message: 'أهلاً', conversationId: '71');
      expect(reply.path, 'chat/message');
      expect(reply.body['conversation_id'], '71');
      expect(reply.body.containsKey('recipients'), isFalse);
    });

    test('the media a message carries keeps the site\'s own names', () {
      final req = chatSendFor(
          message: '', photo: 'p.jpg', video: 'v.mp4', voiceNote: 'n.m4a', conversationId: '71');
      expect(req.body['photo'], 'p.jpg');
      expect(req.body['video'], 'v.mp4');
      expect(req.body['voice_note'], 'n.m4a');
      final plain = chatSendFor(message: 'x', conversationId: '71');
      expect(plain.body.keys.where((k) => k != 'message' && k != 'conversation_id'), isEmpty,
          reason: 'an empty field is not sent at all');
    });
  });

  group('a row of the page\'s own inbox', () {
    test('reads into the row the app already draws', () {
      final row = conversationRowFromPageApi({
        'conversation_id': 57,
        'user_id': 227,
        'seen': false,
        'user_name': 'calltest_a',
        'user_fullname': 'Call Test',
        'user_picture': '',
        'last_message': 'مرحباً، هذه رسالة عضو إلى الصفحة',
        'last_message_time': '2026-12-31 07:56:30',
        'last_message_id': '385',
        'unread_count': 1,
      }, _page);
      expect(row['conversation_id'], '57');
      expect(row['name'], 'Call Test');
      expect(row['picture'], '');
      expect(row['unread_count'], 1);
      expect(row['seen'], '0');
      expect(row['last_message']['message_orginal_decoded'], 'مرحباً، هذه رسالة عضو إلى الصفحة');
      expect(row['page_id'], '12');
    });

    test('a member with no full name is named by their handle', () {
      final row = conversationRowFromPageApi(
          {'conversation_id': 58, 'user_name': 'calltest_a', 'seen': true}, _page);
      expect(row['name'], 'calltest_a');
      expect(row['seen'], '1');
    });
  });
}
