import 'dart:async';

import 'package:flutter/foundation.dart' show ValueNotifier, visibleForTesting;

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

/// The active page's own unread count, mirrored here because both docks are plain widgets with no
/// ref: the shell passes its own copy, the overlay bar holds a user map and nothing else.
final ValueNotifier<int> activePageUnread = ValueNotifier<int>(0);

/// The number the bell shows. While a page speaks it is that page's own unread, from the
/// `page_unread` rows the site answers; while the person speaks it is their live counter.
/// `user_live_notifications_counter` is the person's own number and never counts a page's rows, so
/// reading it under a page showed nothing while the page had unread notifications waiting.
String bellBadge({
  required String personCounter,
  required int pageUnread,
  required String activePage,
}) {
  final id = activePage.trim();
  if (id.isEmpty) return personCounter;
  return '$pageUnread';
}

/// How often the page bell reads its count again while a page speaks. A page's number is not in
/// the user payload the heartbeat refreshes, so without a read of its own the badge kept the
/// number it was built with until the identity switched or the app restarted.
const Duration kPageBellEvery = Duration(seconds: 20);

/// Re-reads the page bell's count while a page speaks. One timer for the shell's lifetime; a tick
/// asks again only while a page is the speaking identity, so the person's own badge (which rides on
/// the user payload) is not read twice.
class PageBellWatcher {
  PageBellWatcher({
    required bool Function() speakingAsPage,
    required void Function() readAgain,
    Duration every = kPageBellEvery,
  })  : _speakingAsPage = speakingAsPage,
        _readAgain = readAgain {
    _timer = Timer.periodic(every, (_) {
      if (_speakingAsPage()) _readAgain();
    });
  }

  final bool Function() _speakingAsPage;
  final void Function() _readAgain;
  Timer? _timer;

  void dispose() {
    _timer?.cancel();
    _timer = null;
  }
}
