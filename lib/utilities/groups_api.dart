import '../../utilities/functions.dart';

/// The site's groups routes, exactly as the site worker documented them.
///
/// The app already had a read-only groups browse on `feed/directory?type=groups`, and that route is
/// deliberately not used here: the site worker asked for one source so the two cannot drift.
///
/// - GET  groups/list  view=suggested|joined|managed|category, category_id, country, language, page
/// - GET  groups/get   group_id or group_name
/// - POST groups/join  group_id
/// - POST groups/leave group_id
///
/// A row carries group_id, group_name, group_title, group_picture, group_members, group_privacy,
/// i_joined, group_admin, category_id, category_name and monetization, which is null or
/// {price, period, period_num, plan_id}.
class GroupsApi {
  GroupsApi._();

  /// Replaceable in tests: the read.
  static Future<Map<String, dynamic>> Function(String path, Map<String, String> query) get =
      (path, query) => sendAPIRequest(path, queryParameters: query);

  /// Replaceable in tests: the writes.
  static Future<Map<String, dynamic>> Function(String path, Map<String, dynamic> body) post =
      (path, body) => sendAPIRequest(path, method: 'POST', body: body);

  static Future<({List<Map> groups, bool hasMore, int page})> list({
    String view = 'suggested',
    String categoryId = '',
    String country = '',
    String language = '',
    int page = 0,
  }) async {
    final r = await get('groups/list', {
      'view': view,
      if (categoryId.isNotEmpty) 'category_id': categoryId,
      if (country.isNotEmpty) 'country': country,
      if (language.isNotEmpty) 'language': language,
      'page': '$page',
    });
    final data = _data(r);
    final rows = data['groups'] ?? data['list'] ?? data['rows'];
    final paging = data['paging'];
    return (
      groups: rows is List ? rows.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList() : const <Map>[],
      hasMore: paging is Map ? paging['has_more'] == true : data['has_more'] == true,
      page: paging is Map ? int.tryParse('${paging['page'] ?? page}') ?? page : page,
    );
  }

  static Future<Map<String, dynamic>> one({String id = '', String name = ''}) async {
    final r = await get('groups/get', {
      if (id.isNotEmpty) 'group_id': id,
      if (name.isNotEmpty) 'group_name': name,
    });
    final data = _data(r);
    final row = data['group'] ?? data;
    return row is Map ? Map<String, dynamic>.from(row) : const <String, dynamic>{};
  }

  /// Join and leave are wired but not called done: the site worker found that a join lands and the
  /// member count moves while the row it answers with comes back with an empty state, and a leave
  /// straight after says the caller is not a member. They stay behind [writesEnabled] until that is
  /// fixed on the site, so no button in the app can tell a person they joined a group the site does
  /// not think they joined.
  static const bool writesEnabled = false;

  static Future<Map<String, dynamic>> join(String id) async => _data(await post('groups/join', {'group_id': id}));

  static Future<Map<String, dynamic>> leave(String id) async => _data(await post('groups/leave', {'group_id': id}));

  static Map<String, dynamic> _data(Map<String, dynamic> r) {
    final body = r['body'];
    final data = body is Map ? body['data'] : null;
    return data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{};
  }
}
