import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/providers/feed_provider.dart';
import 'package:alsrori_app/providers/identity_provider.dart';

/// The site sends one notifications list with `page_id` on every row and no `as_page` at all, so the
/// split between the person's notifications and a page's is made on the rows. Getting it wrong shows
/// one identity's notifications under the other's name, which is the defect this test is here for.
void main() {
  final rows = <dynamic>[
    {'notification_id': 1, 'page_id': 13, 'message': 'رسالة للصفحة'},
    {'notification_id': 2, 'page_id': null, 'message': 'إشعار شخصي'},
    {'notification_id': 3, 'page_id': '9', 'message': 'صفحة تانية'},
    {'notification_id': 4, 'message': 'صف مفيهوش page_id خالص'},
  ];

  tearDown(() => activePageId = '');

  test('the person sees only the rows with no page', () {
    activePageId = '';
    final mine = notificationsForIdentity(rows);
    expect(mine.map((r) => r['notification_id']), [2, 4]);
  });

  test('a page sees only its own rows', () {
    activePageId = '13';
    final page = notificationsForIdentity(rows);
    expect(page.length, 1);
    expect(page.single['notification_id'], 1);
    expect('${page.single['page_id']}', '13');
  });

  test('a page id sent as a string matches the same page id sent as a number', () {
    activePageId = '9';
    final page = notificationsForIdentity(rows);
    expect(page.single['notification_id'], 3);
  });

  test('switching back to the person brings the personal rows back', () {
    activePageId = '13';
    expect(notificationsForIdentity(rows).length, 1);
    activePageId = '';
    expect(notificationsForIdentity(rows).length, 2);
  });
}
