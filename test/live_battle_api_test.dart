import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/live_battle_api.dart';

Map<String, dynamic> ok(Map battle) => {
      'status': 'success',
      'data': {'battle': battle},
    };

void main() {
  test('the host invitation goes to the site route with the seconds it was given', () async {
    late String path;
    late Map body;
    final api = LiveBattleApi(transport: (p, b) async {
      path = p;
      body = b;
      return ok({
        'id': 12,
        'state': 'pending',
        'invite_left': 30,
        'a': {'user_id': '225', 'name': 'Test Host', 'score': 0, 'gifts': 0, 'wins': 1},
        'b': {'user_id': '226', 'name': 'Test Guest', 'score': 0, 'gifts': 0, 'wins': 0},
      });
    });
    final battle = await api.start(postId: '756', opponentUid: '226');
    expect(path, 'live/battle-start');
    expect(body, {'post_id': '756', 'opponent_uid': '226', 'seconds': 180});
    expect(battle.pending, isTrue);
    expect(battle.inviteLeft, 30);
    expect(battle.a.wins, 1);
    expect(battle.shareA, 0.5);
  });

  test('the guest answer sends 1 or 0, not a string', () async {
    late Map body;
    final api = LiveBattleApi(transport: (p, b) async {
      body = b;
      return ok({'id': 12, 'state': 'live', 'seconds_left': 180});
    });
    final battle = await api.answer(postId: '756', accept: true);
    expect(body, {'post_id': '756', 'accept': 1});
    expect(battle.live, isTrue);
    expect(battle.secondsLeft, 180);
  });

  test('a refusal keeps the site\'s own sentence', () async {
    final api = LiveBattleApi(transport: (p, b) async => {
          'status': 'error',
          'message': 'فيه جولة شغالة أو مستنية موافقة',
        });
    expect(
      () => api.start(postId: '756', opponentUid: '226'),
      throwsA(isA<BattleRefused>().having((e) => e.message, 'message',
          'فيه جولة شغالة أو مستنية موافقة')),
    );
  });

  test('the bar reads the score of both sides', () async {
    final api = LiveBattleApi(transport: (p, b) async => ok({
          'id': 12,
          'state': 'live',
          'seconds_left': 42,
          'a': {'score': 30, 'gifts': 3},
          'b': {'score': 10, 'gifts': 1},
        }));
    final battle = await api.answer(postId: '756', accept: false);
    expect(battle.shareA, closeTo(0.75, 0.001));
    expect(battle.a.gifts, 3);
  });

  test('the flat score wins over the nested one, and they are never added', () {
    final b = LiveBattle.from({
      'id': 12,
      'state': 'live',
      'score_a': 40,
      'score_b': 20,
      'gifts_a': 30,
      'gifts_b': 10,
      'likes_a': 6,
      'likes_b': 2,
      'interactions_a': 3,
      'interactions_b': 1,
      'a': {'user_id': '225', 'score': 40, 'gifts': 3, 'likes': 6, 'interactions': 3, 'gift_value': 30},
      'b': {'user_id': '226', 'score': 20, 'gifts': 1, 'likes': 2, 'interactions': 1, 'gift_value': 10},
    })!;
    expect(b.scoreA, 40);
    expect(b.scoreB, 20);
    expect(b.shareA, closeTo(40 / 60, 0.001));
    expect(b.giftsA, 30, reason: 'flat gifts is the coin value, not the count');
    expect(b.a.gifts, 3, reason: 'nested gifts is how many');
    expect(b.a.giftValue, 30);
    expect(b.likesA, 6);
    expect(b.interactionsB, 1);
    /* a is the host, b the guest */
    expect(b.targetUid('a'), '225');
    expect(b.targetUid('b'), '226');
  });

  test('a room with no battle says so instead of inventing one', () {
    expect(LiveBattle.from(null), isNull);
    expect(LiveBattle.from({}), isNull);
  });
}
