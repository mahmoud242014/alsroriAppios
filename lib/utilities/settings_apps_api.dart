import '../../utilities/functions.dart';

/// The site's connected-apps routes: the apps a member used to sign in, and removing one.
///
/// - GET  feed/settings/apps         -> {apps: [{app_auth_id, app_name, app_icon, app_description}]}
/// - POST feed/settings/apps/revoke  app_auth_id
///
/// Names live here only, so a rename is one line.
class SettingsAppsApi {
  SettingsAppsApi._();

  static const String routeList = 'feed/settings/apps';
  static const String routeRevoke = 'feed/settings/apps/revoke';

  static Future<Map<String, dynamic>> Function(String path, Map<String, String> query) get =
      (path, query) => sendAPIRequest(path, queryParameters: query);
  static Future<Map<String, dynamic>> Function(String path, Map<String, dynamic> body) post =
      (path, body) => sendAPIRequest(path, method: 'POST', body: body);

  static Map<String, dynamic> _data(Map<String, dynamic> r) {
    final body = r['body'];
    final data = body is Map ? body['data'] : null;
    return data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{};
  }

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

  static Future<List<Map>> apps() async {
    final data = _data(await get(routeList, const {}));
    final rows = data['apps'];
    return rows is List ? rows.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList() : const <Map>[];
  }

  /// The list after the removal, so the screen redraws from the site's answer, not from a guess.
  static Future<({List<Map> apps, String? said})> remove(String appAuthId) async {
    final r = await post(routeRevoke, {'app_auth_id': appAuthId});
    final said = refusal(r);
    if (said != null) return (apps: const <Map>[], said: said);
    final rows = _data(r)['apps'];
    return (
      apps: rows is List ? rows.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList() : const <Map>[],
      said: null,
    );
  }
}
