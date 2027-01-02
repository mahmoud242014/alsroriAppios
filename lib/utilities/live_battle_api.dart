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
    this.likes = 0,
    this.interactions = 0,
    this.giftValue = 0,
  });

  final String userId;
  final String name;
  final String picture;
  final int level;
  final int score;
  final int gifts;
  final int wins;
  /// The douses this side took during the battle.
  final int likes;
  /// The comments this side took during the battle.
  final int interactions;
  /// What this side's gifts were worth in coins. `gifts` is how many, this is what they cost.
  final int giftValue;

  factory BattleSide.from(Map m) => BattleSide(
        userId: '${m['user_id'] ?? ''}',
        name: '${m['name'] ?? ''}',
        picture: '${m['picture'] ?? ''}',
        level: _i(m['level']),
        score: _i(m['score']),
        gifts: _i(m['gifts']),
        wins: _i(m['wins']),
        likes: _i(m['likes']),
        interactions: _i(m['interactions']),
        giftValue: _i(m['gift_value']),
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
    this.scoreA = 0,
    this.scoreB = 0,
    this.giftsA = 0,
    this.giftsB = 0,
    this.likesA = 0,
    this.likesB = 0,
    this.interactionsA = 0,
    this.interactionsB = 0,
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

  /// The scores as the site states them, flat. They are the same numbers as `a.score`/`b.score`
  /// and are never added together: the flat field is the one the server counts.
  final int scoreA;
  final int scoreB;
  /// What each side's gifts were worth, in coins.
  final int giftsA;
  final int giftsB;
  final int likesA;
  final int likesB;
  final int interactionsA;
  final int interactionsB;

  /// The same battle with the clock this phone is drawing: the site owns the number and the screen
  /// only counts it down between polls, so the bar never shows a time the server did not set.
  LiveBattle withSeconds(int seconds) => LiveBattle(
        id: id,
        state: state,
        leader: leader,
        inviteLeft: inviteLeft,
        secondsLeft: seconds,
        winner: winner,
        a: a,
        b: b,
        scoreA: scoreA,
        scoreB: scoreB,
        giftsA: giftsA,
        giftsB: giftsB,
        likesA: likesA,
        likesB: likesB,
        interactionsA: interactionsA,
        interactionsB: interactionsB,
      );

  /// The side whose uid a douse or a comment is aimed at: `a` is the host, `b` the guest.
  String targetUid(String side) => side == 'b' ? b.userId : a.userId;

  bool get pending => state == 'pending';
  bool get live => state == 'live';
  bool get finished => state == 'done';
  bool get declined => state == 'declined' || state == 'expired';
  bool get on => pending || live;

  /// Which side holds more of the score, for the bar: 0.5 when it is level or empty.
  /// The score the bar draws: the site's flat field, and the nested one only when the flat field is
  /// absent (both are the same number, so they are never added).
  int get shownScoreA => scoreA == 0 && scoreB == 0 ? a.score : scoreA;
  int get shownScoreB => scoreA == 0 && scoreB == 0 ? b.score : scoreB;

  double get shareA {
    final total = shownScoreA + shownScoreB;
    if (total <= 0) return 0.5;
    return shownScoreA / total;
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
      /* the flat field the server counts, and the nested one only when the flat one is absent:
         they are the same number and are never added together */
      scoreA: _flat(raw, 'score_a', raw['a']),
      scoreB: _flat(raw, 'score_b', raw['b']),
      giftsA: _flat(raw, 'gifts_a', raw['a']),
      giftsB: _flat(raw, 'gifts_b', raw['b']),
      likesA: _flat(raw, 'likes_a', raw['a']),
      likesB: _flat(raw, 'likes_b', raw['b']),
      interactionsA: _flat(raw, 'interactions_a', raw['a']),
      interactionsB: _flat(raw, 'interactions_b', raw['b']),
    );
  }
}

/// The flat field when the site sends it, the nested one when it does not. Never both added.
int _flat(Map raw, String key, dynamic nested) {
  final v = raw[key];
  if (v is num) return v.toInt();
  if (v is String && v.trim().isNotEmpty) return int.tryParse(v.trim()) ?? 0;
  if (nested is Map) return BattleSide._i(nested[key.replaceAll('_a', '').replaceAll('_b', '')]);
  return 0;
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

  /// The route's own body, with the site's envelope opened.
  ///
  /// `livePost` hands back the envelope (`statusCode` plus `body`), and the battle routes answer
  /// with `status` and `data` inside that body. Reading the envelope as the answer is what made
  /// every successful start look like «تعذّر بدء الجولة».
  Future<Map<String, dynamic>> _post(String path, Map<String, dynamic> body) async {
    final answer = await (transport ?? _defaultTransport)(path, body);
    final inner = answer['body'];
    if (inner is Map) return Map<String, dynamic>.from(inner);
    return answer;
  }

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
