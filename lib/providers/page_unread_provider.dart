import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../utilities/page_unread.dart';
import 'identity_provider.dart';

/// The unread counts of the pages this account administers, read again whenever the identity
/// switches: the bell under a page shows that page's number, so the read follows the switch.
final pageUnreadProvider = FutureProvider<({List<PageUnread> pages, int total})>((ref) async {
  ref.watch(activeIdentityProvider);
  return loadPageUnread();
});

/// The speaking page's own unread count out of a [pageUnreadProvider] answer; zero when no page
/// speaks or the answer does not name it. A page that is not in the answer has nothing waiting.
int unreadForPage(({List<PageUnread> pages, int total})? answer, String pageId) {
  final id = pageId.trim();
  if (answer == null || id.isEmpty) return 0;
  for (final p in answer.pages) {
    if (p.pageId == id) return p.unread;
  }
  return 0;
}
