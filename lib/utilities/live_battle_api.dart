import 'live_api.dart' show liveGet, livePost;

/// One side of a battle, as the site's own row carries it.
class BattleSide {
  const BattleSide({
    this.userId = '',
    this.name = '',
    this.picture = '',
    this.level = 0,
    this.score = 0,
    this.gifts = 0,
    this.wins = 0,
  });

  final String userId;
  final String name;
  final String picture;
  final int level;
  final int score;
  final int gifts;
  final int wins;

  factory BattleSide.from(Map m) => BattleSide(
        userId: '${m['user_id'] ?? ''}',
        name: '${m['name'] ?? ''}',
        picture: '${m['picture'] ?? ''}',
        level: _i(m['level']),
        score: _i(m['score']),
        gifts: _i(m['gifts']),
        wins: _i(m['wins']),
      );

  static int _i(dynamic v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;
}

/// The battle as the site states it: one row per room, and the app draws it.
///
/// `pending` is the invitation, and it only becomes `live` when the guest accepts; the site closes
/// the row itself when the time is up, so nothing here counts a clock the server is counting.
class LiveBattle {
  const LiveBattle({
    this.id = 0,
    this.state = '',
    this.leader = '',
    this.inviteLeft = 0,
    this.secondsLeft = 0,
    this.winner = '',
    this.a = const BattleSide(),
    this.b = const BattleSide(),
  });

  final int id;

  /// pending | live | done | declined | expired
  final String state;
  final String leader;

  /// seconds, while pending
  final int inviteLeft;

  /// seconds, while live
  final int secondsLeft;
  final String winner;
  final BattleSide a;
  final BattleSide b;

  bool get pending => state == 'pending';
  bool get live => state == 'live';
  bool get finished => state == 'done';
  bool get declined => state == 'declined' || state == 'expired';
  bool get on => pending || live;

  /// Which side holds more of the score, for the bar: 0.5 when it is level or empty.
  double get shareA {
    final total = a.score + b.score;
    if (total <= 0) return 0.5;
    return a.score / total;
  }

  static LiveBattle? from(dynamic raw) {
    if (raw is! Map) return null;
    final id = BattleSide._i(raw['id']);
    if (id == 0) return null;
    return LiveBattle(
      id: id,
      state: '${raw['state'] ?? ''}',
      leader: '${raw['leader'] ?? ''}',
      inviteLeft: BattleSide._i(raw['invite_left']),
      secondsLeft: BattleSide._i(raw['seconds_left']),
      winner: '${raw['winner'] ?? ''}',
      a: raw['a'] is Map ? BattleSide.from(raw['a'] as Map) : const BattleSide(),
      b: raw['b'] is Map ? BattleSide.from(raw['b'] as Map) : const BattleSide(),
    );
  }
}

/// What went wrong, in the site's own Arabic words when it sends them.
class BattleRefused implements Exception {
  BattleRefused(this.message, {this.code = ''});
  final String message;
  final String code;
  @override
  String toString() => message;
}

/// The site's battle routes, by the names it actually publishes.
class LiveBattleApi {
  LiveBattleApi({this.transport});

  /// Replaceable in tests: path and body in, decoded answer out.
  final Future<Map<String, dynamic>> Function(String path, Map<String, dynamic> body)? transport;

  Future<Map<String, dynamic>> _post(String path, Map<String, dynamic> body) =>
      (transport ?? _defaultTransport)(path, body);

  static Future<Map<String, dynamic>> _defaultTransport(
          String path, Map<String, dynamic> body) =>
      livePost(path, body);

  /// The host starts the invitation. `seconds` is the battle length: 60..900, 180 by default.
  Future<LiveBattle> start({
    required String postId,
    required String opponentUid,
    int seconds = 180,
  }) async {
    if (postId.isEmpty) throw BattleRefused('هذا البث غير موجود', code: 'no_post');
    if (opponentUid.isEmpty) throw BattleRefused('اختر ضيفًا على المسرح', code: 'no_guest');
    final clamped = seconds.clamp(60, 900);
    final answer = await _post('live/battle-start', {
      'post_id': postId,
      'opponent_uid': opponentUid,
      'seconds': clamped,
    });
    return _battle(answer, 'battle-start');
  }

  /// The guest answers the invitation. The site refuses after 30 seconds with its own sentence.
  Future<LiveBattle> answer({required String postId, required bool accept}) async {
    if (postId.isEmpty) throw BattleRefused('هذا البث غير موجود', code: 'no_post');
    final answer = await _post('live/battle-answer', {
      'post_id': postId,
      'accept': accept ? 1 : 0,
    });
    return _battle(answer, 'battle-answer');
  }

  /// The host ends it early. The site also ends it on its own when the time runs out.
  Future<LiveBattle> end({required String postId}) async {
    if (postId.isEmpty) throw BattleRefused('هذا البث غير موجود', code: 'no_post');
    final answer = await _post('live/battle-end', {'post_id': postId});
    return _battle(answer, 'battle-end');
  }

  LiveBattle _battle(Map<String, dynamic> answer, String route) {
    final status = '${answer['status'] ?? ''}';
    final data = answer['data'];
    final raw = data is Map ? data['battle'] : null;
    final battle = LiveBattle.from(raw);
    if (battle != null) return battle;
    /* a refusal arrives as a sentence, in Arabic, with the code beside it */
    final message = '${answer['message'] ?? answer['error'] ?? ''}'.trim();
    if (status != 'success' || message.isNotEmpty) {
      throw BattleRefused(message.isEmpty ? 'تعذّر بدء الجولة' : message,
          code: '${answer['code'] ?? route}');
    }
    throw BattleRefused('تعذّر بدء الجولة', code: route);
  }
}
