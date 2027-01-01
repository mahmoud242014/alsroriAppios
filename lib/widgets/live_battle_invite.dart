import 'package:flutter/material.dart';

/// The invitation a guest sees while a battle is pending: who asked, and 30 seconds to answer.
///
/// The countdown is drawn from the site's `invite_left`, never from a timer of the app's own: the
/// server is what expires the invitation, and a phone that guesses would show a live battle that
/// the server already dropped.
class LiveBattleInvite extends StatelessWidget {
  const LiveBattleInvite({
    super.key,
    required this.hostName,
    required this.secondsLeft,
    required this.onAccept,
    required this.onDecline,
  });

  final String hostName;
  final int secondsLeft;
  final VoidCallback onAccept;
  final VoidCallback onDecline;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('live_battle_invite'),
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: const Color(0xFF1B1D24),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFFF3B6B).withValues(alpha: 0.55)),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          const Icon(Icons.bolt, color: Color(0xFFFF3B6B), size: 20),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              '$hostName دعاك لجولة',
              maxLines: 2,
              style: const TextStyle(
                  color: Colors.white, fontSize: 14, fontWeight: FontWeight.w700),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: const Color(0xFFE0A100),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              '${secondsLeft}s',
              key: const ValueKey('live_battle_invite_clock'),
              textDirection: TextDirection.ltr,
              style: const TextStyle(
                  color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800),
            ),
          ),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: FilledButton(
              key: const ValueKey('live_battle_decline'),
              onPressed: onDecline,
              style: FilledButton.styleFrom(
                  backgroundColor: Colors.white.withValues(alpha: 0.14),
                  foregroundColor: Colors.white),
              child: const Text('رفض'),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: FilledButton(
              key: const ValueKey('live_battle_accept'),
              onPressed: onAccept,
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFFFF3B6B)),
              child: const Text('قبول'),
            ),
          ),
        ]),
      ]),
    );
  }
}
