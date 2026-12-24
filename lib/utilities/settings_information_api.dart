import '../../utilities/functions.dart';

/// The site's "download your information" routes: which sections exist, and asking for a copy.
///
/// - GET  feed/settings/information  -> {options: {download_information, download_friends, ...}}
/// - POST feed/settings/information  the same keys as booleans -> {request_id, message}
///
/// Names live here only, so a rename is one line.
class SettingsInformationApi {
  SettingsInformationApi._();

  static const String route = 'feed/settings/information';

  /// The eight keys the site's own form carries, in the order it shows them.
  static const List<String> keys = [
    'download_information',
    'download_friends',
    'download_followings',
    'download_followers',
    'download_pages',
    'download_groups',
    'download_events',
    'download_posts',
  ];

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

  /// Which sections this member actually has. A missing key means the section is not offered.
  static Future<Map<String, bool>> options() async {
    final data = _data(await get(route, const {}));
    final o = data['options'];
    final out = <String, bool>{};
    if (o is Map) {
      for (final k in keys) {
        final v = o[k];
        out[k] = v == true || v == 1 || v == '1';
      }
    }
    return out;
  }

  static Future<({int requestId, String? message, String? said})> request(Map<String, bool> chosen) async {
    final body = <String, dynamic>{for (final k in keys) k: chosen[k] == true};
    final r = await post(route, body);
    final said = refusal(r);
    if (said != null) return (requestId: 0, message: null, said: said);
    final data = _data(r);
    return (
      requestId: int.tryParse('${data['request_id'] ?? 0}') ?? 0,
      message: data['message']?.toString(),
      said: null,
    );
  }
}
