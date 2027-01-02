import 'dart:convert';

import 'functions.dart';
import 'live_gifts.dart';
import 'live_socket.dart' show LiveToken;

/// The Live section, read from the site's own endpoints under /apis/php.
///
/// Everything here is plain JSON; the video surface is Agora and lives in the room screens, not
/// in this file, so the whole data layer can be built and tested before the SDK is added.
///
/// Seams for tests: every request goes through [liveGet] / [livePost], which a test can replace.
Future<Map<String, dynamic>> Function(String path, Map<String, String> query) liveGet =
    (path, query) => sendAPIRequest(path, queryParameters: query);

Future<Map<String, dynamic>> Function(String path, Map<String, dynamic> body) livePost =
    (path, body) => sendAPIRequest(path, method: 'POST', body: body);

bool? _hostFollowing(Object? value) {
  if (value is! Map) return null;
  return switch (value['following']) {true => true, false => false, _ => null};
}

List<Map> _rows(dynamic raw) => raw is List
    ? raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
    : const <Map>[];

String _s(dynamic v) => v == null ? '' : v.toString();
int _i(dynamic v) => v is int ? v : int.tryParse(_s(v)) ?? 0;
bool _b(dynamic v) => v == true || v == 1 || v == '1';

/// The site wraps every answer as {status, data, timestamp}; the app's helper hands back the body.
Map<String, dynamic> liveData(Map<String, dynamic> response) {
  final body = response['body'];
  if (body is Map) {
    final data = body['data'];
    if (data is Map) return Map<String, dynamic>.from(data);
    return Map<String, dynamic>.from(body);
  }
  return <String, dynamic>{};
}

/// What the site itself said about a reply.
///
/// The site answers HTTP 200 and puts its verdict in the body's own `status`, with a `message` for
/// the person when it refuses. Reading statusCode alone called a refusal a success: that is how the
/// app came to say "Nobody is live right now" over a room that was live, and how a refused join
/// lost the site's reason on the way to the screen.
class LiveVerdict {
  final bool ok;
  final String message;
  final Object? status;
  const LiveVerdict(this.ok, {this.message = '', this.status});
}

bool _truthy(dynamic v) {
  if (v == true) return true;
  if (v is num) return v != 0;
  final s = _s(v).trim().toLowerCase();
  return s == '1' || s == '200' || s == 'true' || s == 'success' || s == 'ok';
}

LiveVerdict liveVerdict(Map<String, dynamic> response) {
  final http = response['statusCode'];
  final body = response['body'];
  final map = body is Map ? Map<String, dynamic>.from(body) : const <String, dynamic>{};
  final data = map['data'] is Map ? Map<String, dynamic>.from(map['data'] as Map) : map;
  final message = _s(map['message']).isNotEmpty ? _s(map['message']) : _s(data['message']);
  if (http != 200) return LiveVerdict(false, message: message, status: http);
  /* a reply with no status field at all is an older route that only sets HTTP codes */
  if (!map.containsKey('status')) return LiveVerdict(true, message: message);
  return LiveVerdict(_truthy(map['status']), message: message, status: map['status']);
}

bool liveOk(Map<String, dynamic> response) => liveVerdict(response).ok;

/// A payload that is not the shape the route promises is a failure, never an empty list.
///
/// A wrong method matches no route at all, and the framework's not-found path answers with a page
/// or a redirect: no JSON, no rails. Reading that as "no rooms" is the same lie as swallowing a
/// refusal, arriving by a different door, so a payload missing every key the route promises throws
/// instead. It carries no message of its own: the screen says its Arabic line, because the app has
/// no business inventing the site's words.
void _requireShape(Map<String, dynamic> data, List<String> keys) {
  for (final k in keys) {
    if (data.containsKey(k)) return;
  }
  throw const LiveRefused('shape');
}

/// The site's own refusal, kept as an exception so a screen can tell "nothing is live" apart
/// from "the site said no". [message] is the site's own words, Arabic, and is what the screen
/// shows when it has one.
class LiveRefused implements Exception {
  final Object? code;
  final String message;
  final Object? httpStatus;
  const LiveRefused(this.code, {this.message = '', this.httpStatus});
  @override
  String toString() => 'LiveRefused(code=$code, http=$httpStatus, message=$message)';
}

/// The same check, for the modules that speak the site's live actions themselves (the SFU engine).
/// A refusal read as data is how a room that the site refused looked like a room with no session.
Map<String, dynamic> liveChecked(Map<String, dynamic> response) => _checked(response);

Map<String, dynamic> _checked(Map<String, dynamic> response) {
  final v = liveVerdict(response);
  if (!v.ok) {
    throw LiveRefused(v.status ?? response['statusCode'],
        message: v.message, httpStatus: response['statusCode']);
  }
  return liveData(response);
}

class LiveRoom {
  final String postId;
  final String title;
  final String hostId;
  final String hostName;
  final String hostPicture;
  final bool hostVerified;
  final String cover;

  /// 'closed' or 'open': a closed room's card carries a mark, so a person knows before they tap
  /// that they will have to ask to get in.
  final String privacy;
  final int viewers;
  final int likes;
  final String startedAt;
  final bool ended;
  final String categoryId;
  final String categoryName;

  const LiveRoom({
    required this.postId,
    required this.title,
    required this.hostId,
    required this.hostName,
    required this.hostPicture,
    required this.hostVerified,
    required this.cover,
    this.privacy = 'open',
    required this.viewers,
    required this.likes,
    required this.startedAt,
    required this.ended,
    required this.categoryId,
    required this.categoryName,
  });

  factory LiveRoom.from(Map m) => LiveRoom(
        postId: _s(m['post_id']),
        title: _s(m['title']),
        hostId: _s(m['host_id']),
        hostName: _s(m['host_name']),
        hostPicture: _s(m['host_picture']),
        hostVerified: _b(m['host_verified']),
        cover: _s(m['cover']),
        privacy: _s(m['privacy']).isEmpty ? 'open' : _s(m['privacy']),
        viewers: _i(m['viewers']),
        likes: _i(m['likes']),
        startedAt: _s(m['started_at']),
        ended: _b(m['ended']),
        categoryId: _s(m['category_id']),
        categoryName: _s(m['category_name']),
      );

  static List<LiveRoom> list(dynamic raw) => raw is List
      ? raw.whereType<Map>().map(LiveRoom.from).toList()
      : const <LiveRoom>[];
}

class LiveCategory {
  final String id;
  final String name;

  /// How many rooms are behind this chip, when the site says: the chip shows it.
  final int count;
  const LiveCategory({required this.id, required this.name, this.count = 0});

  factory LiveCategory.from(Map m) => LiveCategory(
        id: _s(m['category_id'] ?? m['id']),
        name: _s(m['name'] ?? m['category_name'] ?? m['title']),
        count: _i(m['count'] ?? m['rooms'] ?? m['total']),
      );

  static List<LiveCategory> list(dynamic raw) => raw is List
      ? raw.whereType<Map>().map(LiveCategory.from).toList()
      : const <LiveCategory>[];
}

/// GET live/sections: the three rails plus the categories and the total live count.
class LiveSections {
  final List<LiveRoom> liveNow;
  final List<LiveRoom> top;
  final List<LiveRoom> following;
  final List<LiveCategory> categories;
  final int total;

  const LiveSections({
    required this.liveNow,
    required this.top,
    required this.following,
    required this.categories,
    required this.total,
  });

  factory LiveSections.from(Map<String, dynamic> data) => LiveSections(
        liveNow: LiveRoom.list(data['live_now']),
        top: LiveRoom.list(data['top']),
        following: LiveRoom.list(data['following']),
        categories: LiveCategory.list(data['categories']),
        total: _i(data['total']),
      );

  bool get isEmpty => liveNow.isEmpty && top.isEmpty && following.isEmpty;
}

/// One live comment. The room answers with the newest page; last_comment_id pulls what is new.
class LiveComment {
  final String id;
  final String userId;
  final String name;
  final String picture;
  final String text;
  final String time;
  const LiveComment({
    required this.id,
    required this.userId,
    required this.name,
    required this.picture,
    required this.text,
    required this.time,
  });

  factory LiveComment.from(Map m) => LiveComment(
        id: _s(m['id'] ?? m['comment_id']),
        userId: _s(m['user_id']),
        name: _s(m['name'] ?? m['user_name']),
        picture: _s(m['picture'] ?? m['user_picture']),
        text: _s(m['text'] ?? m['message']),
        time: _s(m['time'] ?? m['date']),
      );
}

/// One gift in the catalogue, and the balance the sheet shows next to it.
class LiveGift {
  final String id;
  final String name;
  final String image;
  final int price;

  /// The price as the site formats it, with its currency. Shown instead of the bare number so the
  /// app never formats money itself.
  final String priceFormatted;

  /// How this gift enters, leaves and how big it is, as the admin gifts page sets it.
  final GiftLook look;

  const LiveGift({
    required this.id,
    required this.name,
    required this.image,
    required this.price,
    this.priceFormatted = '',
    this.look = const GiftLook(),
  });

  factory LiveGift.from(Map m) => LiveGift(
        id: _s(m['gift_id'] ?? m['id']),
        name: _s(m['name'] ?? m['title']),
        image: _s(m['image'] ?? m['picture']),
        price: _i(m['price'] ?? m['amount']),
        priceFormatted: _s(m['price_formatted']),
        look: GiftLook.from(m),
      );

  static List<LiveGift> list(dynamic raw) =>
      raw is List ? raw.whereType<Map>().map(LiveGift.from).toList() : const <LiveGift>[];
}

/// GET live/room: the room, its counters, the newest comments, the gift catalogue and the wallet.
class LiveRoomState {
  final LiveRoom room;
  final int viewers;
  final int likes;
  final bool ended;
  /// 'closed' or 'open'. A closed room hands out no stream until the host lets the person in.
  final String privacy;

  /// What this person may do: host, accepted, invited, pending, refused, or open.
  final String access;

  /// The people waiting at a closed room's door, for the host: user_id, name and picture.
  final List<Map> requests;

  /// Who is inside, for the host: user_id, name, picture and whether they are a viewer or a guest.
  final List<Map> members;

  /// The caller's own id, so the feed can mark the host's own lines.
  final String meId;

  /// This caller's follow state for the room host. Unknown on older servers.
  final bool? followsHost;
  final List<Map> guests;

  bool get acceptedGuest => queue['state'] == 'accepted' && queue['mode'] == 'guest';

  /// People who came in since the cursor: id, user_id, name, picture. The site draws each one as
  /// «<name> انضم للبث» in the feed.
  final List<Map> joins;

  /// Likes since the cursor: id, name. Each one is a feed line too: «<name> أعجب بالبث».
  final List<Map> hearts;
  final int heartsTotal;

  /// The site's level chip for a person, as {user_id: 'LVn'}. It rides on the state payload rather
  /// than on each comment row, so the feed looks the id up.
  final Map<String, String> levels;

  /// This person's place at a closed room's door: state, mode, note, and ahead, which is how many
  /// asked before them.
  final Map<String, dynamic> queue;

  /// The running battle, when the host started one: id, state, seconds_left, winner, and the two
  /// sides with their names, levels, scores and wins.
  final Map<String, dynamic>? battle;

  /// Guest seats: taken and max.
  final Map<String, dynamic> guestSlots;

  final List<LiveComment> comments;
  final List<LiveGift> gifts;

  /// The gifts sent since the caller's cursor, ready to draw, with each one's own size, entry and
  /// exit already resolved from its admin row.
  final List<LiveGiftEvent> events;
  final List<LiveGift> catalog;
  final Map<String, dynamic> wallet;

  const LiveRoomState({
    required this.room,
    required this.viewers,
    required this.likes,
    required this.ended,
    this.privacy = 'open',
    this.access = 'open',
    this.requests = const [],
    this.members = const [],
    this.meId = '',
    this.followsHost,
    this.guests = const [],
    this.joins = const [],
    this.hearts = const [],
    this.heartsTotal = 0,
    this.levels = const {},
    this.queue = const {},
    this.battle,
    this.guestSlots = const {},
    required this.comments,
    required this.gifts,
    this.events = const [],
    required this.catalog,
    required this.wallet,
  });

  /// The look of each gift in the catalogue, keyed by gift id: the same rows the site reads.
  Map<String, GiftLook> get giftLooks => {for (final g in catalog) g.id: g.look};

  factory LiveRoomState.from(Map<String, dynamic> data) {
    final room = data['room'] is Map ? Map<String, dynamic>.from(data['room'] as Map) : <String, dynamic>{};
    if (_s(room['host_id']).isEmpty && _s(data['host_id']).isNotEmpty) room['host_id'] = data['host_id'];
    final comments = data['comments'];
    return LiveRoomState(
      room: LiveRoom.from(room),
      viewers: _i(data['viewers']),
      likes: _i(data['likes']),
      ended: _b(data['ended']) || _b(room['ended']),
      /* the site reads both places: the payload and the room inside it */
      privacy: _s(data['privacy'] ?? room['privacy']).isEmpty
          ? 'open'
          : _s(data['privacy'] ?? room['privacy']),
      access: _s(data['access']).isEmpty ? 'open' : _s(data['access']),
      requests: data['requests'] is List
          ? (data['requests'] as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
          : const [],
      members: data['members'] is List
          ? (data['members'] as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
          : const [],
      meId: _s(data['me_id'] ?? room['me_id']),
      followsHost: _hostFollowing(data['follow']),
      guests: _rows(data['guests']),
      joins: _rows(data['joins']),
      hearts: _rows(data['hearts']),
      heartsTotal: _i(data['hearts_total']),
      levels: data['levels'] is Map
          ? {
              for (final e in (data['levels'] as Map).entries) '${e.key}': '${e.value}'
            }
          : const {},
      queue: data['queue'] is Map ? Map<String, dynamic>.from(data['queue'] as Map) : const {},
      battle: data['battle'] is Map ? Map<String, dynamic>.from(data['battle'] as Map) : null,
      guestSlots: data['guest_slots'] is Map ? Map<String, dynamic>.from(data['guest_slots'] as Map) : const {},
      comments: comments is List
          ? comments.whereType<Map>().map(LiveComment.from).toList()
          : const <LiveComment>[],
      gifts: LiveGift.list(data['gifts']),
      events: () {
        final looks = {
          for (final g in LiveGift.list(data['gifts_catalog'])) g.id: g.look
        };
        final raw = data['gifts'];
        if (raw is! List) return const <LiveGiftEvent>[];
        return raw
            .whereType<Map>()
            .map((e) => LiveGiftEvent.fromPoll(Map<String, dynamic>.from(e), settings: looks))
            .where((e) => e.id.isNotEmpty)
            .toList();
      }(),
      catalog: LiveGift.list(data['gifts_catalog']),
      wallet: data['wallet'] is Map ? Map<String, dynamic>.from(data['wallet'] as Map) : <String, dynamic>{},
    );
  }
}

/// What the site answers when a host goes live or a viewer joins: the channel to connect to.
class LiveCredentials {
  final String postId;
  final String channel;
  final String uid;
  final String token;
  final String appId;
  final String title;

  /// The site keeps one open room per host: a start for a host who already has one hands that
  /// room back instead of opening a second. The host's new title and cover would never appear.
  final bool reused;
  const LiveCredentials({
    required this.postId,
    required this.channel,
    required this.uid,
    required this.token,
    required this.appId,
    required this.title,
    this.reused = false,
  });

  factory LiveCredentials.from(Map<String, dynamic> data) => LiveCredentials(
        postId: _s(data['post_id']),
        channel: _s(data['channel']),
        uid: _s(data['uid']),
        token: _s(data['token']),
        appId: _s(data['app_id']),
        title: _s(data['title']),
        reused: _b(data['reused']),
      );

  bool get isUsable => channel.isNotEmpty && appId.isNotEmpty && uid.isNotEmpty;
}

/// The Live endpoints, one function each, named after the routes the site published.
/// Credentials returned for the site's WebRTC mesh, not an Agora channel token.
class LiveRtcCredentials {
  final LiveToken socketToken;
  final List<Map<String, dynamic>> iceServers;

  const LiveRtcCredentials(this.socketToken, this.iceServers);

  factory LiveRtcCredentials.from(Map<String, dynamic> data) {
    final url = Uri.tryParse(_s(data['url']));
    final uid = _s(data['uid']);
    final token = _s(data['token']);
    final expiry = _i(data['expires_in']);
    final ice = data['ice'];
    // Keep the bearer token on the site's realtime origin, even on a malformed response.
    if (url == null || url.scheme != 'wss' || url.host != 'live.alsrori.com' ||
        url.userInfo.isNotEmpty || url.hasPort || url.hasQuery || url.hasFragment ||
        (url.path.isNotEmpty && url.path != '/') ||
        token.isEmpty || _i(uid) <= 0 || expiry <= 0 || ice is! List ||
        ice.any((entry) => entry is! Map || !entry.containsKey('urls'))) {
      throw const FormatException('Invalid live RTC credentials');
    }
    return LiveRtcCredentials(
      LiveToken(token: token, uid: uid, expiresIn: expiry, url: url.toString()),
      List.unmodifiable(ice.map((entry) => Map<String, dynamic>.unmodifiable(entry as Map))),
    );
  }
}

class LiveApi {
  LiveApi._();

  static Future<LiveSections> sections() async {
    final data = _checked(await liveGet('live/sections', const {}));
    _requireShape(data, const ['live_now', 'top', 'following', 'total']);
    return LiveSections.from(data);
  }

  static Future<(List<LiveRoom>, List<LiveCategory>)> rooms({
    String categoryId = '',
    String sort = '',
    int limit = 20,
    int offset = 0,
  }) async {
    final data = _checked(await liveGet('live/rooms', {
      if (categoryId.isNotEmpty) 'category_id': categoryId,
      if (sort.isNotEmpty) 'sort': sort,
      'limit': '$limit',
      'offset': '$offset',
    }));
    _requireShape(data, const ['rooms']);
    return (LiveRoom.list(data['rooms']), LiveCategory.list(data['categories']));
  }

  static Future<LiveRoomState> room(String postId,
      {String lastCommentId = '',
      String lastGiftId = '',
      String lastHeartId = '',
      String lastJoinId = ''}) async {
    /* the site's own four cursors: without the heart and join ones the room repeats every like and
       every arrival on every poll */
    final data = _checked(await liveGet('live/room', {
      'post_id': postId,
      if (lastCommentId.isNotEmpty) 'last_comment_id': lastCommentId,
      if (lastGiftId.isNotEmpty) 'last_gift_id': lastGiftId,
      if (lastHeartId.isNotEmpty) 'last_heart_id': lastHeartId,
      if (lastJoinId.isNotEmpty) 'last_join_id': lastJoinId,
    }));
    _requireShape(data, const ['room']);
    return LiveRoomState.from(data);
  }

  static Future<LiveCredentials> start({
    required String title,
    required String categoryId,
    required bool tips,
    bool closed = false,
    String coverBase64 = '',
  }) async =>
      LiveCredentials.from(_checked(await livePost('live/start', {
        'title': title,
        'category_id': categoryId,
        'tips': tips ? '1' : '0',
        /* a closed room: the host lets each person in, or invites them. The site's field is
           posts_live.room_privacy, sent as the string it stores, and it answers with privacy back */
        'privacy': closed ? 'closed' : 'open',
        if (coverBase64.isNotEmpty) 'cover': coverBase64,
      })));

  /// Asks the host of a closed room to let this person in. The site answers with the state to show:
  /// pending when the ask landed. Someone already admitted gets their existing state back, so this
  /// is not a refusal route.
  static Future<String> requestAccess(String postId, {String mode = 'viewer', String note = ''}) async {
    final data = _checked(await livePost('live/request-access', {
      'post_id': postId,
      /* the site's own two modes, and a note up to 200 characters that the host reads */
      'mode': mode == 'guest' ? 'guest' : 'viewer',
      if (note.trim().isNotEmpty) 'note': note.trim(),
    }));
    return _s(data['state']).isEmpty ? 'pending' : _s(data['state']);
  }

  /// Taking the ask back. The site's action is cancel-request; every live route the site answers is
  /// spelled with a hyphen, which is why the underscore spellings never reached it.
  static Future<bool> cancelRequest(String postId) async =>
      liveVerdict(await livePost('live/cancel-request', {'post_id': postId})).ok;

  /// The host's queue, polled on its own: requests, members and how many invites are left this hour.
  /// The members are also inside the room state; this is for the queue, not a second truth.
  static Future<({List<Map> requests, List<Map> members, int invitesLeft})> requests(String postId) async {
    /* the site answers the host's queue inside the room read as well, and on its own route; the room
       read is what the host's screen polls, so a request lands without opening anything */
    final data = _checked(await liveGet('live/room', {'post_id': postId}));
    List<Map> rows(dynamic raw) => raw is List
        ? raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
        : const <Map>[];
    return (
      requests: rows(data['requests']),
      members: rows(data['members']),
      invitesLeft: _i(data['invites_left']),
    );
  }

  /// The site's own member search for inviting: host only, two characters minimum, and it already
  /// leaves out the asker, anyone invited or inside, blocks in either direction and anyone banned.
  static Future<List<Map>> memberSearch(String postId, String q) async {
    final data = _checked(await liveGet('live/member_search', {'post_id': postId, 'q': q}));
    final raw = data['members'] ?? data['users'] ?? data['results'];
    return raw is List
        ? raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
        : const <Map>[];
  }

  /// The host's answer to one person at the door: in as a viewer, in as a guest, or refused.
  /// [mode] is the site's own word (viewer or guest), sent with the accept flag.
  static Future<bool> decideRequest(String postId, String userId,
          {required bool accept, String mode = 'viewer'}) async =>
      liveOk(await livePost('live/decide-request',
          {'post_id': postId, 'user_id': userId, 'accept': accept, 'mode': mode}));

  /// A member already inside is a viewer or a guest; the host changes that without re-admitting.
  static Future<bool> setMode(String postId, String userId, {required String mode}) async =>
      liveOk(await livePost('live/set-mode', {'post_id': postId, 'user_id': userId, 'mode': mode}));

  /// Taking a guest back out. The site marks a removal as state refused, so a success here is the
  /// site's answer, not an error.
  static Future<bool> remove(String postId, String userId) async =>
      liveOk(await livePost('live/remove', {'post_id': postId, 'user_id': userId}));

  /// The people the host can invite: the site's own friends list for this room, not a name typed
  /// from memory.
  static Future<List<Map>> friends(String postId) async {
    final data = _checked(await livePost('live/friends', {'post_id': postId}));
    final raw = data['friends'] ?? data['users'] ?? data['list'];
    return raw is List
        ? raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
        : const <Map>[];
  }

  /// The host invites a member by the site's own id, from the member search. They still have to
  /// accept, and the site refuses a duplicate with its own sentence.
  static Future<String> invite(String postId, String userId) async {
    final data = _checked(await livePost('live/invite', {'post_id': postId, 'user_id': userId}));
    return _s(data['state']).isEmpty ? 'invited' : _s(data['state']);
  }

  /// Claiming an invitation. The site answers accepted for an invitation that was there, and none
  /// for someone who was never invited: none is a no-op, not a failure.
  static Future<String> acceptInvite(String postId) async {
    final data = _checked(await livePost('live/accept-invite', {'post_id': postId}));
    return _s(data['state']);
  }

  /// The host starts a round against a guest who is on the stage. The seconds are the site's own
  /// default (300) unless he asks for another length.
  static Future<Map<String, dynamic>> battleStart(String postId,
      {required String opponentId, int seconds = 300}) async {
    final data = _checked(await livePost('live/battle_start', {
      'post_id': postId,
      'opponent_id': opponentId,
      'seconds': '$seconds',
    }));
    return data;
  }

  static Future<bool> battleEnd(String postId) async =>
      liveVerdict(await livePost('live/battle_end', {'post_id': postId})).ok;

  static Future<bool> end(String postId) async =>
      liveOk(await livePost('live/end', {'post_id': postId}));

  static Future<bool> followHost(String postId) async {
    final data = _checked(await livePost('live/follow', {'post_id': postId}));
    return data['self'] != true && _hostFollowing(data) == true;
  }

  static Future<LiveRtcCredentials> rtc(String postId) async {
    final response = await liveGet('live/rtc', {'post_id': postId});
    if (!liveOk(response)) throw const FormatException('Unable to obtain live RTC credentials');
    return LiveRtcCredentials.from(liveData(response));
  }

  static Future<LiveCredentials> join(String postId) async =>
      LiveCredentials.from(_checked(await livePost('live/join', {'post_id': postId})));

  static Future<bool> leave(String postId) async =>
      liveOk(await livePost('live/leave', {'post_id': postId}));

  /// A comment in the room. [targetUid] is the side of a battle it is aimed at: the site counts a
  /// comment for whoever it names, and a comment with no target is not counted for anyone.
  static Future<String> comment(String postId, String text, {String targetUid = ''}) async {
    final data = _checked(await livePost('live/comment', {
      'post_id': postId,
      'text': text,
      if (targetUid.isNotEmpty) 'target_uid': int.tryParse(targetUid) ?? targetUid,
    }));
    return _s(data['id']);
  }

  /// A douse in the room. `count` goes as a number, which is what the route reads, and
  /// [targetUid] names the battle side it counts for.
  static Future<int> like(String postId, {int count = 1, String targetUid = ''}) async {
    final n = count.clamp(1, 20);
    final data = _checked(await livePost('live/like', {
      'post_id': postId,
      'count': n,
      if (targetUid.isNotEmpty) 'target_uid': int.tryParse(targetUid) ?? targetUid,
    }));
    return _i(data['likes']);
  }

  static Future<List<Map>> viewers(String postId) async {
    final data = _checked(await liveGet('live/viewers', {'post_id': postId}));
    final raw = data['viewers'];
    return raw is List ? raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList() : const [];
  }

  static Future<(List<LiveGift>, Map<String, dynamic>, String, List<String>)> gifts() async {
    final data = _checked(await liveGet('live/gifts', const {}));
    return parseGifts(data);
  }

  /// The gifts answer as a record, kept pure so a test can hand it an older server's answer - one
  /// with no my_frequent key at all - and prove the app reads it as an empty list.
  static (List<LiveGift>, Map<String, dynamic>, String, List<String>) parseGifts(
      Map<String, dynamic> data) {
    /* my_frequent is the account's own most-sent list, most-sent first then most recent, at most
       eight. An older server sends no such field at all, which reads the same as an empty one. */
    final raw = data['my_frequent'];
    final frequent = raw is List
        ? [
            for (final e in raw)
              if (e is Map) _s(e['gift_id'] ?? e['id']) else _s(e),
          ].where((id) => id.isNotEmpty).toList()
        : const <String>[];
    return (
      LiveGift.list(data['gifts']),
      data['wallet'] is Map ? Map<String, dynamic>.from(data['wallet'] as Map) : <String, dynamic>{},
      _s(data['currency']),
      frequent,
    );
  }

  /// What one gift did: the amount, how it split between host and platform, and the new balance.
  static Future<Map<String, dynamic>> sendGift(String postId, String giftId) async =>
      _checked(await livePost('live/gift', {'post_id': postId, 'gift_id': giftId}));

  /// The cover frame the host screen captures from the preview, as base64 JPEG without a prefix.
  static String coverFromJpegBytes(List<int> bytes) => base64Encode(bytes);
}
