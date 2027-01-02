import 'package:flutter/material.dart';

import '../utilities/live_battle_api.dart';

/// The battle strip across the top of a live room: two names, the clock, the score each side has
/// taken from gifts, and the share between them. It draws what the site says and counts nothing
/// itself: the server closes the battle when the time is up.
class LiveBattleBar extends StatelessWidget {
  const LiveBattleBar({
    super.key,
    required this.battle,
    this.now,
    this.pickedSide = '',
    this.onPickSide,
    this.onClose,
  });

  /// The height the strip takes in the room's top area, so the stage can reserve it and the seats
  /// never start under the bar. A pending invitation carries its own line under the clock, which is
  /// the one state that is taller.
  static const double height = 76;

  static double heightFor(LiveBattle battle) {
    if (battle.pending) return 98;
    if (battle.finished) return 100;
    return height;
  }

  final LiveBattle battle;

  /// The tick the countdown is drawn from, so a test can hold the clock still.
  final DateTime? now;

  /// The side this person is aiming at: 'a' the host, 'b' the guest. A douse or a comment then
  /// carries that side's uid, which is what makes it count for them in the battle.
  final String pickedSide;
  final void Function(String side)? onPickSide;

  /// Closes the winner's line: the round is over, and the person has read it.
  final VoidCallback? onClose;

  String _clock() {
    if (battle.pending) return '${battle.inviteLeft}s';
    final s = battle.secondsLeft;
    final m = s ~/ 60;
    final r = s % 60;
    return '$m:${r.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final share = battle.shareA.clamp(0.05, 0.95);
    return Container(
      key: const ValueKey('live_battle_bar'),
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          Expanded(child: _side(battle.a, side: 'a', leading: true)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: battle.pending
                    ? const Color(0xFFE0A100).withValues(alpha: 0.9)
                    : const Color(0xFFE53935),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                _clock(),
                key: const ValueKey('live_battle_clock'),
                textDirection: TextDirection.ltr,
                style: const TextStyle(
                    color: Colors.white, fontSize: 13, fontWeight: FontWeight.w800),
              ),
            ),
          ),
          Expanded(child: _side(battle.b, side: 'b', leading: false)),
        ]),
        const SizedBox(height: 6),
        /* the share: one bar, the two scores as much of it as they hold */
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: Row(children: [
            Expanded(
              flex: (share * 1000).round(),
              child: Container(key: const ValueKey('live_battle_share_a'), height: 7,
                  color: const Color(0xFFFF3B6B)),
            ),
            Expanded(
              flex: ((1 - share) * 1000).round(),
              child: Container(key: const ValueKey('live_battle_share_b'), height: 7,
                  color: const Color(0xFF3BA6FF)),
            ),
          ]),
        ),
        if (battle.pending)
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text('في انتظار موافقة الضيف',
                style: TextStyle(color: Colors.white70, fontSize: 11.5)),
          ),
        if (battle.finished && battle.winner.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Flexible(
                child: Text(
                  _winnerLine(),
                  key: const ValueKey('live_battle_winner'),
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      color: Colors.white, fontSize: 13, fontWeight: FontWeight.w800),
                ),
              ),
              if (onClose != null)
                GestureDetector(
                  key: const ValueKey('live_battle_close'),
                  behavior: HitTestBehavior.opaque,
                  onTap: onClose,
                  child: const Padding(
                    padding: EdgeInsetsDirectional.only(start: 8),
                    child: Icon(Icons.close, color: Colors.white70, size: 16),
                  ),
                ),
            ]),
          ),
      ]),
    );
  }

  String _winnerLine() {
    if (battle.winner == 'draw') return 'تعادل';
    final w = battle.winner == 'a' ? battle.a : battle.b;
    return 'الفائز: ${w.name} — ${w.score}';
  }

  Widget _side(BattleSide s, {required String side, required bool leading}) {
    final name = s.name.isEmpty ? '—' : s.name;
    final picked = pickedSide == side;
    /* the score the server counts: the flat field, not a sum of anything */
    final score = side == 'a' ? battle.shownScoreA : battle.shownScoreB;
    final gifts = side == 'a' ? battle.giftsA : battle.giftsB;
    final column = Column(
      crossAxisAlignment: leading ? CrossAxisAlignment.start : CrossAxisAlignment.end,
      children: [
        Text(name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: leading ? TextAlign.start : TextAlign.end,
            style: const TextStyle(
                color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700)),
        const SizedBox(height: 2),
        Text('$score  ·  $gifts',
            key: ValueKey('live_battle_score_$side'),
            textDirection: TextDirection.ltr,
            style: TextStyle(
                color: picked ? Colors.white : Colors.white70,
                fontSize: 11,
                fontWeight: picked ? FontWeight.w800 : FontWeight.w400)),
      ],
    );
    if (onPickSide == null) return column;
    /* the whole side is the target: a person taps the name they want their douse to count for */
    return GestureDetector(
      key: ValueKey('live_battle_pick_$side'),
      behavior: HitTestBehavior.opaque,
      onTap: () => onPickSide!(side),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        decoration: BoxDecoration(
          color: picked ? Colors.white.withValues(alpha: 0.12) : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
              color: picked ? Colors.white.withValues(alpha: 0.5) : Colors.transparent),
        ),
        child: column,
      ),
    );
  }
}
