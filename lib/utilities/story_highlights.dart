import 'dart:math';

import 'functions.dart';

/// Story highlights: the site's routes, read and write. The read routes answer with the usual
/// envelope (HTTP 200 plus status "success"); a 400 or 404 means the highlight is not there, which
/// the profile shows as no highlights rather than as an error. Writes carry an event id so a retry
/// after an unknown outcome cannot create the same highlight twice: the site answers duplicate:true
/// for a replay.
///
/// Routes (from the website agent):
///   GET  feed/stories/highlights?user_id=me (or a numeric user id)
///   GET  feed/stories/highlight?id=N
///   GET  feed/stories/highlight/choices?offset=0&limit=30
///   POST feed/stories/highlight/create {title, cover_media_id?}
///   POST feed/stories/highlight/update {id, title?, cover_media_id?}   (0 clears the cover)
///   POST feed/stories/highlight/delete {id}
///   POST feed/stories/highlight/add    {id, media_ids:[...]}
///   POST feed/stories/highlight/remove {id, media_ids:[...]}

/// Replaceable in tests. Same shape as sendAPIRequest for the parts the client uses.
Future<Map<String, dynamic>> Function(
  String path, {
  String method,
  Map<String, dynamic>? body,
  Map<String, String>? query,
}) storyHighlightsApi = (path, {String method = 'GET', Map<String, dynamic>? body, Map<String, String>? query}) =>
    sendAPIRequest(path, method: method, body: body, queryParameters: query);

/// How long a highlight write may take before its outcome counts as unknown.
Duration storyHighlightTimeout = const Duration(seconds: 20);

/// One highlight on a profile.
class StoryHighlight {
  final int id;
  final int userId;
  final String title;
  final int count;
  final String cover;
  final int coverMediaId;
  final String time;
  final List<HighlightStory> stories;
  const StoryHighlight({
    required this.id,
    this.userId = 0,
    this.title = '',
    this.count = 0,
    this.cover = '',
    this.coverMediaId = 0,
    this.time = '',
    this.stories = const [],
  });

  bool get isEmpty => id <= 0;
}

/// One story inside a highlight. [expired] marks a story older than the site's 24 hours; its media
/// URL still works, so the viewer can still show it.
class HighlightStory {
  final int mediaId;
  final int storyId;
  final String source;
  final bool isPhoto;
  final String text;
  final String time;
  final bool expired;
  const HighlightStory({
    required this.mediaId,
    this.storyId = 0,
    this.source = '',
    this.isPhoto = false,
    this.text = '',
    this.time = '',
    this.expired = false,
  });
}

/// The result of a write. [done] means the site stored it; [unknown] means the outcome could not be
/// read, so the caller keeps the same event id and offers a retry instead of resending on its own.
class HighlightWriteResult {
  final bool done;
  final bool duplicate;
  final bool unknown;
  final String? error;
  final StoryHighlight? highlight;
  const HighlightWriteResult({
    this.done = false,
    this.duplicate = false,
    this.unknown = false,
    this.error,
    this.highlight,
  });
}

/// The media id of one story inside a highlight.
///
/// The site writes it with the prefix that says where the media came from — `s:` a story, `p:` a
/// photo, `v:` a video — so `s:62` is media 62. Reading it as a plain number gave 0, the parser
/// skipped the story, the list came back empty, and `visibleHighlights` then dropped the highlight:
/// no highlight rendered on any profile at all.
int _mediaIdOf(dynamic v) {
  if (v is int) return v;
  if (v is num) return v.toInt();
  final text = '${v ?? ''}'.trim();
  if (text.isEmpty) return 0;
  final colon = text.indexOf(':');
  final digits = colon >= 0 ? text.substring(colon + 1) : text;
  return int.tryParse(digits.trim()) ?? 0;
}

int _asInt(dynamic v) {
  if (v is int) return v;
  if (v is num) return v.toInt();
  return int.tryParse('$v') ?? 0;
}

String _asString(dynamic v) => v == null ? '' : '$v';

bool _asBool(dynamic v) {
  if (v is bool) return v;
  if (v is num) return v != 0;
  final s = '$v'.toLowerCase();
  return s == '1' || s == 'true' || s == 'yes';
}

StoryHighlight _parseHighlight(dynamic raw) {
  if (raw is! Map) return const StoryHighlight(id: 0);
  final stories = <HighlightStory>[];
  final list = raw['stories'];
  if (list is List) {
    for (final s in list) {
      if (s is! Map) continue;
      final mediaId = _mediaIdOf(s['media_id']);
      if (mediaId <= 0) continue;
      stories.add(HighlightStory(
        mediaId: mediaId,
        storyId: _asInt(s['story_id']),
        source: _asString(s['source']),
        isPhoto: _asBool(s['is_photo']),
        text: _asString(s['text']),
        time: _asString(s['time']),
        expired: _asBool(s['expired']),
      ));
    }
  }
  return StoryHighlight(
    id: _asInt(raw['highlight_id'] ?? raw['id']),
    userId: _asInt(raw['user_id']),
    title: decodeHtmlEntities(_asString(raw['title'])),
    count: _asInt(raw['count']),
    cover: _asString(raw['cover']),
    coverMediaId: _asInt(raw['cover_media_id']),
    time: _asString(raw['time']),
    stories: stories,
  );
}

/// A stable event id the site accepts (8-64 characters of A-Z a-z 0-9 _ -).
String newHighlightEventId() {
  const abc = 'abcdefghijklmnopqrstuvwxyz0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ_-';
  final r = Random.secure();
  return 'hl_${DateTime.now().millisecondsSinceEpoch}_${List.generate(10, (_) => abc[r.nextInt(abc.length)]).join()}';
}

/// The highlights worth drawing. A highlight whose item list is empty must not appear: the tile
/// would claim stories and open onto nothing, and absent from the strip is better than a tile that
/// lies.
///
/// The items are the test, not the count: the site builds each tile's stories in one query for the
/// whole list and drops items whose media is gone, so an empty array means there is nothing to open
/// even when a count says otherwise.
List<StoryHighlight> visibleHighlights(List<StoryHighlight> all) =>
    [for (final h in all) if (h.stories.isNotEmpty) h];

class StoryHighlightsClient {
  /// The highlights on a profile. An empty list means none, a refusal, or an unreadable answer;
  /// the caller shows the empty state in all three cases.
  Future<List<StoryHighlight>> forUser(String userId) async {
    final body = await _get('feed/stories/highlights', {'user_id': userId});
    final list = body?['data'];
    if (list is! List) return const [];
    return [for (final h in list) if (_parseHighlight(h).id > 0) _parseHighlight(h)];
  }

  /// One highlight with its stories.
  Future<StoryHighlight> one(int id) async {
    final body = await _get('feed/stories/highlight', {'id': '$id'});
    return _parseHighlight(body?['data']);
  }

  /// The caller's own story media for the picker, newest first. [nextOffset] is a page index; it is
  /// 0 when there is no more.
  Future<HighlightChoices> choices({int offset = 0, int limit = 30}) async {
    final body = await _get('feed/stories/highlight/choices', {'offset': '$offset', 'limit': '$limit'});
    final data = body?['data'];
    final rows = <HighlightStory>[];
    if (data is List) {
      for (final s in data) {
        if (s is! Map) continue;
        /* the site names a story's media `s:84` and an old highlight's photo `p:11`, so the prefix
           has to come off before the number is read. `_asInt` returned 0 for `s:84` and the row was
           dropped: the picker then said the member had no stories at all. */
        final mediaId = _mediaIdOf(s['media_id']);
        if (mediaId <= 0) continue;
        rows.add(HighlightStory(
          mediaId: mediaId,
          storyId: _asInt(s['story_id']),
          source: _asString(s['source']),
          isPhoto: _asBool(s['is_photo']),
          text: _asString(s['text']),
          time: _asString(s['time']),
          expired: _asBool(s['expired']),
        ));
      }
    }
    final more = _asBool(body?['has_more'] ?? body?['data_has_more']);
    return HighlightChoices(
      stories: rows,
      hasMore: more,
      nextOffset: more ? _asInt(body?['next_offset']) : 0,
    );
  }

  Future<HighlightWriteResult> create(String title, {int coverMediaId = 0, String? eventId}) =>
      _post('feed/stories/highlight/create', {
        'title': title,
        if (coverMediaId > 0) 'cover_media_id': coverMediaId,
      }, eventId);

  Future<HighlightWriteResult> update(int id, {String? title, int? coverMediaId, String? eventId}) =>
      _post('feed/stories/highlight/update', {
        'id': id,
        if (title != null) 'title': title,
        if (coverMediaId != null) 'cover_media_id': coverMediaId,
      }, eventId);

  Future<HighlightWriteResult> delete(int id, {String? eventId}) =>
      _post('feed/stories/highlight/delete', {'id': id}, eventId);

  Future<HighlightWriteResult> addMedia(int id, List<int> mediaIds, {String? eventId}) =>
      _post('feed/stories/highlight/add', {'id': id, 'media_ids': mediaIds}, eventId);

  Future<HighlightWriteResult> removeMedia(int id, List<int> mediaIds, {String? eventId}) =>
      _post('feed/stories/highlight/remove', {'id': id, 'media_ids': mediaIds}, eventId);

  Future<Map<String, dynamic>?> _get(String path, Map<String, String> query) async {
    try {
      final r = await storyHighlightsApi(path, method: 'GET', query: query).timeout(storyHighlightTimeout);
      final b = r['body'];
      if (r['statusCode'] == 200 && b is Map && b['status'] == 'success') return Map<String, dynamic>.from(b);
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<HighlightWriteResult> _post(String path, Map<String, dynamic> body, String? eventId) async {
    final id = (eventId == null || eventId.isEmpty) ? newHighlightEventId() : eventId;
    try {
      final r = await storyHighlightsApi(path, method: 'POST', body: {...body, 'event_id': id})
          .timeout(storyHighlightTimeout);
      final b = r['body'];
      final code = r['statusCode'];
      if (code == 200 && b is Map && b['status'] == 'success') {
        return HighlightWriteResult(
          done: true,
          duplicate: _asBool(b['duplicate']),
          highlight: (b['data'] is Map && _parseHighlight(b['data']).id > 0) ? _parseHighlight(b['data']) : null,
        );
      }
      if (code is int && code >= 400 && code < 500 && b is Map && b['message'] != null) {
        return HighlightWriteResult(error: '${b['message']}');
      }
      return const HighlightWriteResult(unknown: true);
    } catch (_) {
      return const HighlightWriteResult(unknown: true);
    }
  }
}

/// One page of the caller's own story media for the highlight picker.
class HighlightChoices {
  final List<HighlightStory> stories;
  final bool hasMore;
  final int nextOffset;
  const HighlightChoices({this.stories = const [], this.hasMore = false, this.nextOffset = 0});
}
