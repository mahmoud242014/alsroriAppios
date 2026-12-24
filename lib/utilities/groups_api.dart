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

  /// `page` is one-based: the site reads it from 1 (it read it as a zero-based index until 19 Dec and
  /// skipped the first page). Replaceable in tests: the read.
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
    int page = 1,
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

  /// Join and leave are on: the site proved a join that answers approved with the count moving, a
  /// leave after it, a closed group coming back pending with the count unchanged, and the admin
  /// refused for joining his own group.
  static const bool writesEnabled = true;

  static Future<Map<String, dynamic>> join(String id) async => _data(await post('groups/join', {'group_id': id}));

  static Future<Map<String, dynamic>> leave(String id) async => _data(await post('groups/leave', {'group_id': id}));

  static Map<String, dynamic> _data(Map<String, dynamic> r) {
    final body = r['body'];
    final data = body is Map ? body['data'] : null;
    return data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{};
  }

  /* ---- The admin side, built by the site worker from the agreed contract. One constant each, so a
     rename changes this block and nothing else. All of these need the group's admin except the two
     reads; the site answers 403 to anyone else and the app shows its message. ---- */

  static const String routeCreate = 'groups/create';
  static const String routeUpdate = 'groups/update';
  static const String routeDelete = 'groups/delete';
  static const String routeMembers = 'groups/members';
  static const String routeMemberRemove = 'groups/member/remove';
  static const String routeMemberRole = 'groups/member/role';
  static const String routeRequests = 'groups/requests';
  static const String routeRequestApprove = 'groups/request/approve';
  static const String routeRequestDecline = 'groups/request/decline';
  static const String routeInvite = 'groups/invite';

  /// The site's own message when it refuses, so a form shows its words. Null on success.
  static String? refusal(Map<String, dynamic> r) {
    final body = r['body'];
    if (body is! Map) return null;
    final status = '${body['status'] ?? ''}'.toLowerCase();
    final code = int.tryParse('${r['statusCode'] ?? 200}') ?? 200;
    if (status == 'error' || status == 'fail' || code >= 400) {
      final m = body['message'] ?? body['error'];
      return m == null ? 'error' : '$m';
    }
    return null;
  }

  /// A create and an edit post the same fields; `id` decides which route it is.
  static Future<({Map<String, dynamic>? group, String? said})> save({
    String id = '',
    required String title,
    required String username,
    required String privacy,
    required String categoryId,
    String description = '',
  }) async {
    final body = <String, dynamic>{
      if (id.isNotEmpty) 'group_id': id,
      /* the site's create takes `name`; `title` is what its list answers back */
      'name': title.trim(),
      'username': username.trim(),
      'privacy': privacy,
      'category_id': categoryId,
      'description': description.trim(),
    };
    final r = await post(id.isEmpty ? routeCreate : routeUpdate, body);
    final said = refusal(r);
    if (said != null) return (group: null, said: said);
    final data = _data(r);
    final row = data['group'] ?? data;
    return (group: row is Map ? Map<String, dynamic>.from(row) : null, said: null);
  }

  static Future<({List<Map> members, int total, bool hasMore})> members(String id, {int page = 1}) async {
    final data = _data(await get(routeMembers, {'group_id': id, 'page': '$page'}));
    final rows = data['members'];
    final paging = data['paging'];
    return (
      members: rows is List ? rows.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList() : const <Map>[],
      total: int.tryParse('${data['total'] ?? 0}') ?? 0,
      hasMore: paging is Map ? paging['has_more'] == true : false,
    );
  }

  static Future<({List<Map> requests, int total})> requests(String id, {int page = 1}) async {
    final data = _data(await get(routeRequests, {'group_id': id, 'page': '$page'}));
    final rows = data['requests'];
    return (
      requests: rows is List ? rows.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList() : const <Map>[],
      total: int.tryParse('${data['total'] ?? 0}') ?? 0,
    );
  }

  static Future<({bool ok, String? said})> remove(String id) async {
    final r = await post(routeDelete, {'group_id': id});
    final said = refusal(r);
    return (ok: said == null, said: said);
  }

  static Future<({int invited, int skipped, String? said})> invite(String id, List<String> userIds) async {
    final r = await post(routeInvite, {'group_id': id, 'user_ids': userIds});
    final said = refusal(r);
    if (said != null) return (invited: 0, skipped: 0, said: said);
    final data = _data(r);
    return (
      invited: int.tryParse('${data['invited'] ?? 0}') ?? 0,
      skipped: int.tryParse('${data['skipped'] ?? 0}') ?? 0,
      said: null,
    );
  }

  static Future<({bool ok, int members, String? said})> answerRequest(String id, String userId, bool accept) async {
    final r = await post(accept ? routeRequestApprove : routeRequestDecline,
        {'group_id': id, 'user_id': userId});
    final said = refusal(r);
    if (said != null) return (ok: false, members: 0, said: said);
    return (ok: true, members: int.tryParse('${_data(r)['members_total'] ?? 0}') ?? 0, said: null);
  }

  /// One raised role on the site: `moderator` and `admin` are both stored as admin, and `member`
  /// puts it back down. The answer carries the role the site ended up with.
  static Future<({bool ok, bool? isAdmin, String? said})> setAdmin(String id, String userId, bool admin) async {
    final r = await post(routeMemberRole,
        {'group_id': id, 'user_id': userId, 'role': admin ? 'admin' : 'member'});
    final said = refusal(r);
    if (said != null) return (ok: false, isAdmin: null, said: said);
    final d = _data(r);
    final role = '${d['role'] ?? ''}';
    final v = d['is_admin'] ?? (role == 'admin' || role == 'moderator');
    return (ok: true, isAdmin: v == true || v == 1 || v == '1', said: null);
  }

  static Future<({bool ok, String? said})> kick(String id, String userId) async {
    final r = await post(routeMemberRemove, {'group_id': id, 'user_id': userId});
    final said = refusal(r);
    return (ok: said == null, said: said);
  }

}
