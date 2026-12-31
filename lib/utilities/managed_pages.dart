import 'package:flutter/foundation.dart' show visibleForTesting;

import 'functions.dart';

/// A page this account administers: the identity a comment can be written as.
class ManagedPage {
  final String id;
  final String name;
  final String picture;
  const ManagedPage({required this.id, required this.name, required this.picture});

  /// The same page as a comment author: the site answers a comment written as a page with the
  /// page's name and picture, and a row drawn before that answer lands has to look the same.
  Map<String, dynamic> get asAuthor => {
        'author_name': name,
        'author_picture': picture,
        'author_id': id,
        'user_id': id,
      };
}

/// The request behind [loadManagedPages]. Replaceable in tests.
@visibleForTesting
Future<Map<String, dynamic>> Function() managedPagesRequest =
    () => sendAPIRequest('feed/pages', queryParameters: {'view': 'manage'});

/// The pages this account administers, newest answer each call.
///
/// `feed/pages?view=manage` answers with a list of the pages the signed-in account is an admin of,
/// so an empty list means this person has no page to speak as and no selector is drawn at all.
/// An unreadable answer is an empty list: a failed read must not invent a page.
Future<List<ManagedPage>> loadManagedPages() async {
  Map<String, dynamic> r;
  try {
    r = await managedPagesRequest();
  } catch (_) {
    return const <ManagedPage>[];
  }
  if (r['statusCode'] != 200) return const <ManagedPage>[];
  final body = r['body'];
  final data = body is Map ? body['data'] : null;
  if (data is! List) return const <ManagedPage>[];
  final pages = <ManagedPage>[];
  for (final row in data.whereType<Map>()) {
    final id = '${row['page_id'] ?? row['id'] ?? ''}'.trim();
    /* 0 and an empty id are the site's "no page", never a page called nothing */
    if (id.isEmpty || id == '0') continue;
    /* The site names a page's picture `page_picture` and answers a full URL on the public routes;
       the manage view has also been seen with the plain `picture` and with a path relative to the
       site, so every field is read and a bare path is resolved before it reaches an avatar. */
    final raw = '${row['page_picture'] ?? row['page_picture_thumb'] ?? row['picture'] ?? row['page_logo'] ?? row['logo'] ?? ''}';
    pages.add(ManagedPage(
      id: id,
      name: '${row['page_name'] ?? row['name'] ?? row['page_title'] ?? ''}',
      picture: absoluteImageUrl(raw),
    ));
  }
  return pages;
}
