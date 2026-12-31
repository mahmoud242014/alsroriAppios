import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/chat_identity.dart';
import 'package:alsrori_app/utilities/managed_pages.dart';

/// A page's inbox shows the member's words, not the site's markup: `last_message` arrives either as
/// the words or as an object carrying them, a `preview` sits beside it, and a message can hold
/// escaped tags. Every shape is read, and the text is flattened before it is drawn.
void main() {
  const page = ManagedPage(id: '13', name: 'Page Notify Test', picture: '');

  Map<String, dynamic> rowWith(Object? last, {String? preview}) => {
        'conversation_id': 67,
        'user_id': 228,
        'user_fullname': 'Call Test',
        'user_name': 'calltest_b',
        'user_picture': '',
        'last_message': last,
        'last_message_time': '2026-12-31 11:29:57',
        'last_message_id': '412',
        'unread_count': 1,
        if (preview != null) 'preview': preview,
      };

  String lastOf(Map<String, dynamic> row) =>
      '${(row['last_message'] as Map)['message_decoded']}';

  test('a plain string is the words themselves', () {
    final row = conversationRowFromPageApi(rowWith('أهلاً بيك'), page);
    expect(lastOf(row), 'أهلاً بيك');
    expect(row['name'], 'Call Test');
    expect(row['time'], '2026-12-31 11:29:57');
  });

  test('an object carrying the words is read, not printed as a map', () {
    final row = conversationRowFromPageApi(rowWith({'message': 'رسالة من 228'}), page);
    expect(lastOf(row), 'رسالة من 228');
    expect(lastOf(row), isNot(contains('{')));
  });

  test('markup and escaped tags are flattened', () {
    final row = conversationRowFromPageApi(
        rowWith('&lt;dir=ltr&gt;hi&lt;/dir&gt; <span>STK-1</span>'), page);
    expect(lastOf(row), isNot(contains('&lt;')));
    expect(lastOf(row), isNot(contains('<span>')));
    expect(lastOf(row), isNot(contains('dir=ltr')));
    expect(lastOf(row), contains('STK-1'));
  });

  test('an empty last_message falls back to the preview', () {
    final row = conversationRowFromPageApi(rowWith('', preview: 'معاينة'), page);
    expect(lastOf(row), 'معاينة');
  });

  test('the page the row belongs to is carried to the thread', () {
    final row = conversationRowFromPageApi(rowWith('x'), page);
    expect(row['page_id'], '13');
    expect(row['page_name'], 'Page Notify Test');
  });

  test('every message in a page thread is signed by whoever wrote it', () {
    final rows = pageMessagesWithNames([
      {'message_id': 412, 'user_id': 228, 'is_page': false, 'message': 'أهلاً'},
      {'message_id': 413, 'user_id': 0, 'is_page': true, 'message': 'أهلاً بيك'},
    ], memberName: 'Call Test', pageName: 'Page Notify Test');
    expect(rows[0]['user_fullname'], 'Call Test');
    expect(rows[1]['page_name'], 'Page Notify Test');
    /* the page's own name goes where the bubble reads it, and the member's where it reads that */
    expect(rows[1]['user_fullname'], isNull);
    expect(rows[0]['page_name'], isNull);
  });

  test('the member\'s own name is kept, and the page is named by the thread\'s page', () {
    final rows = pageMessagesWithNames([
      {'user_id': 228, 'is_page': false, 'sender_name': 'اسم من السيرفر'},
      {'user_id': 0, 'is_page': true, 'page_name': 'اسم تاني للصفحة'},
    ], memberName: 'Call Test', pageName: 'Page Notify Test');
    /* a name the server sent for the member stays */
    expect(rows[0]['sender_name'], 'اسم من السيرفر');
    expect(rows[0]['user_fullname'], isNull);
    /* the page is one page with one name: the thread's own page wins over a row that says
       something else, so the same page never appears under two names in its inbox */
    expect(rows[1]['page_name'], 'Page Notify Test');
  });
}
