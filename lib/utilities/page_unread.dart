import 'package:flutter/foundation.dart' show visibleForTesting;

import 'functions.dart';

/// The unread notifications of one page this account administers.
class PageUnread {
  final String pageId;
  final String name;
  final String picture;
  final int unread;
  const PageUnread({
    required this.pageId,
    required this.name,
    required this.picture,
    required this.unread,
  });
}

/// The request behind [loadPageUnread]. Replaceable in tests.
@visibleForTesting
Future<Map<String, dynamic>> Function() pageUnreadRequest =
    () => sendAPIRequest('feed/notifications');

/// The unread count of each page this account administers, and their total.
///
/// The site answers `feed/notifications` with `page_unread` (one row per administered page) and
/// `page_unread_total`; every admin of a page sees the same number. An unreadable answer is an
/// empty list and a zero, never a made-up count.
Future<({List<PageUnread> pages, int total})> loadPageUnread() async {
  const empty = (pages: <PageUnread>[], total: 0);
  Map<String, dynamic> r;
  try {
    r = await pageUnreadRequest();
  } catch (_) {
    return empty;
  }
  if (r['statusCode'] != 200) return empty;
  final body = r['body'];
  if (body is! Map) return empty;
  final raw = body['page_unread'];
  final pages = <PageUnread>[];
  if (raw is List) {
    for (final row in raw.whereType<Map>()) {
      final id = '${row['page_id'] ?? ''}'.trim();
      if (id.isEmpty || id == '0') continue;
      final unread = int.tryParse('${row['unread'] ?? ''}') ?? 0;
      pages.add(PageUnread(
        pageId: id,
        name: '${row['page_name'] ?? row['page_title'] ?? ''}',
        picture: '${row['page_picture'] ?? ''}',
        unread: unread,
      ));
    }
  }
  final total = int.tryParse('${body['page_unread_total'] ?? ''}') ??
      pages.fold<int>(0, (sum, p) => sum + p.unread);
  return (pages: pages, total: total);
}
