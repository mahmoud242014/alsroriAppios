import 'package:flutter/material.dart';

import '../utilities/live_battle_api.dart';

/// The battle strip across the top of a live room: two names, the clock, the score each side has
/// taken from gifts, and the share between them. It draws what the site says and counts nothing
/// itself: the server closes the battle when the time is up.
class LiveBattleBar extends StatelessWidget {
  const LiveBattleBar({super.key, required this.battle, this.now});

  final LiveBattle battle;

  /// The tick the countdown is drawn from, so a test can hold the clock still.
  final DateTime? now;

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
          Expanded(child: _side(battle.a, leading: true)),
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
          Expanded(child: _side(battle.b, leading: false)),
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
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              _winnerLine(),
              key: const ValueKey('live_battle_winner'),
              textAlign: TextAlign.center,
              style: const TextStyle(
                  color: Colors.white, fontSize: 13, fontWeight: FontWeight.w800),
            ),
          ),
      ]),
    );
  }

  String _winnerLine() {
    if (battle.winner == 'draw') return 'تعادل';
    final w = battle.winner == 'a' ? battle.a : battle.b;
    return 'الفائز: ${w.name} — ${w.score}';
  }

  Widget _side(BattleSide s, {required bool leading}) {
    final name = s.name.isEmpty ? '—' : s.name;
    return Column(
      crossAxisAlignment: leading ? CrossAxisAlignment.start : CrossAxisAlignment.end,
      children: [
        Text(name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: leading ? TextAlign.start : TextAlign.end,
            style: const TextStyle(
                color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700)),
        const SizedBox(height: 2),
        Text('${s.score}  ·  ${s.gifts}',
            textDirection: TextDirection.ltr,
            style: const TextStyle(color: Colors.white70, fontSize: 11)),
      ],
    );
  }
}
