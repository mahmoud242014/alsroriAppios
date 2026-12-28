import '../../utilities/functions.dart';

/// The site's event routes, and the one place their names live.
///
/// The app could only read events. The site worker built the rest from the agreed contract
/// (`docs/endpoints-spec.md`): create, edit, delete, members, invite. Every route name is a constant
/// here, so a rename changes this file and nothing else.
///
/// - GET  events/list    page
/// - POST events/create  title, description?, start_date, end_date, location, privacy, category_id?
/// - POST events/update  event_id + any create field
/// - POST events/delete  event_id
/// - POST events/rsvp    event_id, answer = going|interested|declined
/// - POST events/invite  event_id, user_ids[]
///
/// `events/list` already answers a row of `event_id, title, cover, start_date, end_date, place,
/// is_online, privacy, category_id, category_name, ...`; create and update answer that same row plus
/// `going_count, interested_count, i_going, i_interested, host_id, host_name`. The site keeps
/// `events/list` as it is, so the app reads the list's names and nothing else.
///
/// The envelope is `{status: "success", data: {...}, timestamp}` / `{status: "error", message,
/// timestamp}`, and the HTTP code is what carries 200/400/401/403/404/409.
class EventsApi {
  EventsApi._();

  static const String routeList = 'events/list';
  static const String routeCreate = 'events/create';
  static const String routeUpdate = 'events/update';
  static const String routeDelete = 'events/delete';
  static const String routeRsvp = 'events/rsvp';
  static const String routeMembers = 'events/members';
  static const String routeInvite = 'events/invite';

  /// Replaceable in tests: the read.
  static Future<Map<String, dynamic>> Function(String path, Map<String, String> query) get =
      (path, query) => sendAPIRequest(path, queryParameters: query);

  /// Replaceable in tests: the writes.
  static Future<Map<String, dynamic>> Function(String path, Map<String, dynamic> body) post =
      (path, body) => sendAPIRequest(path, method: 'POST', body: body);

  static Map<String, dynamic> _data(Map<String, dynamic> r) {
    final body = r['body'];
    final data = body is Map ? body['data'] : null;
    return data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{};
  }

  /// The site's own message when it refuses (`{status: "error", message: ...}`), so a form shows
  /// the site's words instead of a generic line. Null when the answer was a success.
  static String? refusal(Map<String, dynamic> r) {
    final body = r['body'];
    final code = int.tryParse('${r['statusCode'] ?? 200}') ?? 200;
    final status = body is Map ? '${body['status'] ?? ''}'.toLowerCase() : '';
    if (code >= 400 || status == 'error' || status == 'fail') {
      final m = body is Map ? (body['message'] ?? body['error']) : null;
      return m == null ? 'error' : '$m';
    }
    return null;
  }

  static Future<({List<Map> events, bool hasMore, int page})> list({int page = 1}) async {
    final data = _data(await get(routeList, {'page': '$page'}));
    final rows = data['events'] ?? data['list'] ?? data['rows'];
    final paging = data['paging'];
    return (
      events: rows is List ? rows.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList() : const <Map>[],
      hasMore: paging is Map ? paging['has_more'] == true : data['has_more'] == true,
      page: paging is Map ? int.tryParse('${paging['page'] ?? page}') ?? page : page,
    );
  }

  /// A create and an edit post the same fields; `id` decides which route it is.
  ///
  /// The dates go as the site's own `start_date` / `end_date` strings, formatted `yyyy-MM-dd HH:mm`,
  /// which is what its form posts. The site refuses an end before its start, and so does this: the
  /// check happens before the call so the error lands beside the field, not after a round trip.
  static Future<({Map<String, dynamic>? event, String? said})> save({
    String id = '',
    required String title,
    required String location,
    required DateTime startAt,
    required DateTime endAt,
    required String categoryId,
    String description = '',
    String privacy = 'public',
  }) async {
    if (!endAt.isAfter(startAt)) return (event: null, said: 'end_before_start');
    final body = <String, dynamic>{
      if (id.isNotEmpty) 'event_id': id,
      'title': title.trim(),
      'location': location.trim(),
      /* the site's own two names, proven with a real call that created an event and deleted it:
         start_date / end_date as `yyyy-MM-dd HH:mm`. The app used to post start_at / end_at, which
         the site does not read, so an event created from the phone had no time at all. */
      'start_date': eventDate(startAt),
      'end_date': eventDate(endAt),
      'category_id': categoryId,
      'description': description.trim(),
      'privacy': privacy,
    };
    final r = await post(id.isEmpty ? routeCreate : routeUpdate, body);
    final said = refusal(r);
    if (said != null) return (event: null, said: said);
    final data = _data(r);
    final row = data['event'] ?? data;
    return (event: row is Map ? Map<String, dynamic>.from(row) : null, said: null);
  }

  static Future<({bool ok, String? said})> delete(String id) async {
    final r = await post(routeDelete, {'event_id': id});
    final said = refusal(r);
    return (ok: said == null, said: said);
  }

  static Future<({int invited, int skipped, String? said})> invite(String id, List<String> userIds) async {
    final r = await post(routeInvite, {'event_id': id, 'user_ids': userIds});
    final said = refusal(r);
    if (said != null) return (invited: 0, skipped: 0, said: said);
    final data = _data(r);
    return (
      invited: int.tryParse('${data['invited'] ?? 0}') ?? 0,
      skipped: int.tryParse('${data['skipped'] ?? 0}') ?? 0,
      said: null,
    );
  }

  /// Who is on the event, with the two counts the site answers beside the list.
  static Future<({List<Map> members, int going, int interested, bool hasMore})> members(String id,
      {int page = 1}) async {
    final data = _data(await get(routeMembers, {'event_id': id, 'page': '$page'}));
    final rows = data['members'] ?? data['users'];
    final paging = data['paging'];
    return (
      members: rows is List ? rows.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList() : const <Map>[],
      going: int.tryParse('${data['going_count'] ?? 0}') ?? 0,
      interested: int.tryParse('${data['interested_count'] ?? 0}') ?? 0,
      hasMore: paging is Map ? paging['has_more'] == true : false,
    );
  }

  /// Going / interested / declined, the site's own three answers.
  static Future<({String? answer, String? said})> rsvp(String id, String answer) async {
    final r = await post(routeRsvp, {'event_id': id, 'answer': answer});
    final said = refusal(r);
    if (said != null) return (answer: null, said: said);
    return (answer: '${_data(r)['answer'] ?? answer}', said: null);
  }
}

/// The site's date format for an event form: `yyyy-MM-dd HH:mm`, in the device's own time.
String eventDate(DateTime d) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${d.year}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
}
