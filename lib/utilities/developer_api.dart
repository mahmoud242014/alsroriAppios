import 'dart:convert';
import 'dart:io';

import 'functions.dart' show sendAPIRequest;

/// The site's developer portal, read and written as JSON instead of carried as its own pages.
///
///   GET  feed/developer/categories          every category
///   GET  feed/developer/apps                the token holder's own apps
///   GET  feed/developer/apps/{id}           one app, its key's last four, its people
///   POST feed/developer/apps                create
///   POST feed/developer/apps/{id}           edit, any single field is enough
///   POST feed/developer/apps/{id}/keys      a new key, answered once
///   POST feed/developer/apps/{id}/share     share with a member, or take it back
///
/// The envelope is the site's usual one: `{status, message, data}`, and an app that is not this
/// member's answers 404 with "App not found" — which the screens draw as *not there*, never as
/// *forbidden*, because the site does not tell the two apart on purpose.

/// One call to the site. Injected so a test can answer it without a network.
typedef DeveloperCall = Future<Map<String, dynamic>> Function(
    String endpoint, Map<String, dynamic>? body);

Future<Map<String, dynamic>> _siteCall(String endpoint, Map<String, dynamic>? body) =>
    body == null
        ? sendAPIRequest(endpoint)
        : sendAPIRequest(endpoint, method: 'POST', body: body);

DeveloperCall developerCall = _siteCall;

/// The site answered in its own words: [message] is what it said, [notFound] is a 404.
class DeveloperError implements Exception {
  final String message;
  final bool notFound;
  const DeveloperError(this.message, {this.notFound = false});
  @override
  String toString() => message;
}

/// The `data` of an answer, as a map. A refusal becomes a [DeveloperError].
Map<String, dynamic> _dataOf(Map<String, dynamic> response) {
  final code = response['statusCode'];
  final body = response['body'];
  final map = body is Map ? Map<String, dynamic>.from(body) : <String, dynamic>{};
  final status = '${map['status'] ?? ''}';
  if (code != 200 || status == 'error') {
    throw DeveloperError(
      '${map['message'] ?? ''}'.trim().isEmpty ? 'The site did not answer' : '${map['message']}',
      notFound: code == 404,
    );
  }
  final data = map['data'];
  if (data is Map) return Map<String, dynamic>.from(data);
  /* a few routes answer the object itself under `data` absent: keep the body rather than nothing */
  return map;
}

List<Map<String, dynamic>> _listOf(Map<String, dynamic> response) {
  final code = response['statusCode'];
  final body = response['body'];
  final map = body is Map ? Map<String, dynamic>.from(body) : <String, dynamic>{};
  if (code != 200 || '${map['status'] ?? ''}' == 'error') {
    throw DeveloperError(
      '${map['message'] ?? ''}'.trim().isEmpty ? 'The site did not answer' : '${map['message']}',
      notFound: code == 404,
    );
  }
  final data = map['data'];
  final rows = data is List ? data : (data is Map ? data['apps'] ?? data['items'] : null);
  if (rows is! List) return const [];
  return rows.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
}

String _first(Map row, List<String> keys) {
  for (final k in keys) {
    final v = row[k];
    if (v != null && '$v'.trim().isNotEmpty) return '$v'.trim();
  }
  return '';
}

/// One app as the screens draw it. Field names are read through one place, so the site's own
/// spelling of a field is a single edit here and nothing else.
class DeveloperApp {
  final String id;
  final String name;
  final String slug;
  final String description;
  final String domain;
  final String redirectUrl;

  /// The icon as the site answers it: a full URL, built from the file name that was sent.
  final String icon;
  final String category;
  final String categoryId;
  final String keyLast4;
  final String keyCreated;
  final String created;

  /// The members this app is shared with: `user_id`, `user_name`, `user_fullname`.
  final List<Map<String, dynamic>> people;

  const DeveloperApp({
    required this.id,
    required this.name,
    required this.slug,
    required this.description,
    required this.domain,
    required this.redirectUrl,
    required this.icon,
    required this.category,
    required this.categoryId,
    required this.keyLast4,
    required this.keyCreated,
    required this.created,
    required this.people,
  });

  static DeveloperApp from(Map<String, dynamic> row) {
    final people = row['shared_with'] ?? row['participants'];
    final keys = row['keys'];
    final key = keys is List && keys.isNotEmpty && keys.first is Map
        ? Map<String, dynamic>.from(keys.first as Map)
        : const <String, dynamic>{};
    return DeveloperApp(
      id: _first(row, const ['id', 'app_auth_id']),
      name: _first(row, const ['name', 'app_name']),
      slug: _first(row, const ['slug']),
      description: _first(row, const ['description', 'app_description']),
      domain: _first(row, const ['domain', 'app_domain']),
      redirectUrl: _first(row, const ['redirect_url', 'app_redirect_url']),
      icon: _first(row, const ['icon', 'app_icon']),
      category: _first(row, const ['category_name']),
      categoryId: _first(row, const ['category_id', 'category']),
      keyLast4: _first(row, const ['key_last4']).isNotEmpty
          ? _first(row, const ['key_last4'])
          : _first(key, const ['last4']),
      keyCreated: _first(key, const ['created']),
      created: _first(row, const ['created']),
      people: people is List
          ? people.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
          : const [],
    );
  }
}

/// A category the site offers for a new app.
class DeveloperCategory {
  final String id;
  final String name;
  const DeveloperCategory(this.id, this.name);

  static DeveloperCategory from(Map<String, dynamic> row) => DeveloperCategory(
        _first(row, const ['id', 'category_id']),
        _first(row, const ['name', 'category_name', 'title']),
      );
}

/// What the icon route answered: the file name the site now holds, and how many uploads are left
/// this hour (the site's own ceiling, -1 when it did not say).
class DeveloperIconUploaded {
  final String file;
  final int remaining;
  const DeveloperIconUploaded(this.file, this.remaining);
}

/// Uploads one picture and answers the name the site gave it. Injected so a test never posts.
typedef DeveloperIconUploader = Future<DeveloperIconUploaded> Function(File file);

Future<DeveloperIconUploaded> _siteIconUpload(File file) async {
  final response = await sendAPIRequest(
    'feed/developer/apps/icon',
    method: 'UPLOAD',
    body: const <String, String>{},
    files: [file.path],
  );
  final data = _dataOf(response);
  final name = _first(data, const ['file', 'filename', 'icon']);
  if (name.isEmpty) throw const DeveloperError('The site did not send a file name');
  return DeveloperIconUploaded(name, int.tryParse('${data['remaining'] ?? ''}') ?? -1);
}

DeveloperIconUploader developerIconUpload = _siteIconUpload;

/// The key the site showed once. Nothing here is stored: it is drawn, copied if the member asks,
/// and gone when the screen closes.
class DeveloperKey {
  final String key;
  const DeveloperKey(this.key);
}

class DeveloperApi {
  const DeveloperApi();

  Future<List<DeveloperCategory>> categories() async {
    final rows = _listOf(await developerCall('feed/developer/categories', null));
    return rows.map(DeveloperCategory.from).toList();
  }

  Future<List<DeveloperApp>> apps() async {
    final rows = _listOf(await developerCall('feed/developer/apps', null));
    return rows.map(DeveloperApp.from).toList();
  }

  Future<DeveloperApp> app(String id) async =>
      DeveloperApp.from(_dataOf(await developerCall('feed/developer/apps/$id', null)));

  /// Creates the app. The answer carries the whole key, once.
  Future<({DeveloperApp app, DeveloperKey? key})> create(Map<String, dynamic> fields) async {
    final data = _dataOf(await developerCall('feed/developer/apps', fields));
    final app = DeveloperApp.from(data);
    final key = _first(data, const ['key', 'api_key', 'app_key']);
    return (app: app, key: key.isEmpty ? null : DeveloperKey(key));
  }

  Future<DeveloperApp> update(String id, Map<String, dynamic> fields) async =>
      DeveloperApp.from(_dataOf(await developerCall('feed/developer/apps/$id', fields)));

  /// A new key. The site answers with the whole key once and never again.
  Future<DeveloperKey> newKey(String id) async {
    final data = _dataOf(await developerCall('feed/developer/apps/$id/keys', const {}));
    final key = _first(data, const ['key', 'api_key', 'app_key']);
    if (key.isEmpty) throw const DeveloperError('The site did not send a key');
    return DeveloperKey(key);
  }

  /// Shares the app with a member, or takes it back. One route: `action` says which.
  Future<void> share(String id, {required String who, bool revoke = false}) async {
    final numeric = int.tryParse(who);
    _dataOf(await developerCall('feed/developer/apps/$id/share', {
      if (numeric != null) 'user_id': numeric else 'username': who,
      'action': revoke ? 'revoke' : 'share',
    }));
  }
}

/// The body a create or an edit sends, from what the form holds. One place, so the site's own
/// field names live here and nowhere else.
Map<String, dynamic> developerAppFields({
  required String name,
  required String description,
  required String domain,
  required String redirectUrl,
  required String icon,
  required String categoryId,
  bool forCreate = true,
}) {
  final body = <String, dynamic>{
    'name': name,
    'description': description,
    'domain': domain,
    'redirect_url': redirectUrl,
    /* the site wants the name of a file it already holds, not an address */
    'icon': icon,
    'category': categoryId,
  };
  /* an edit sends only what it has: the site takes any single field on its own */
  if (!forCreate) body.removeWhere((_, v) => '$v'.trim().isEmpty);
  return body;
}

/// For a test that wants the request bodies as the site would see them.
String developerFieldsAsJson(Map<String, dynamic> fields) => jsonEncode(fields);
