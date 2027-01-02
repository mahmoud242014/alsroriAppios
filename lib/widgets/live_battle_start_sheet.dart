import 'package:flutter/material.dart';

/// One guest the host can invite: who they are, and the id the site's route takes.
class BattleGuest {
  const BattleGuest({required this.uid, required this.name, this.picture = ''});
  final String uid;
  final String name;
  final String picture;
}

/// The host's picker: the guests on the stage, one choice, then start.
///
/// It answers with the guest's uid, which is what `live/battle-start` takes as `opponent_uid`. The
/// sheet never starts anything itself: the screen owns the call, so a refusal comes back to the room
/// and is shown there, in the site's own words.
class LiveBattleStartSheet extends StatefulWidget {
  const LiveBattleStartSheet({super.key, required this.guests, this.seconds = 180});

  final List<BattleGuest> guests;
  final int seconds;

  @override
  State<LiveBattleStartSheet> createState() => _LiveBattleStartSheetState();
}

class _LiveBattleStartSheetState extends State<LiveBattleStartSheet> {
  String _picked = '';

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            const Icon(Icons.bolt, color: Color(0xFFFF3B6B), size: 20),
            const SizedBox(width: 6),
            const Expanded(
              child: Text('ابدأ جولة',
                  style: TextStyle(
                      color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800)),
            ),
            Text('${widget.seconds ~/ 60} دقايق',
                style: const TextStyle(color: Colors.white54, fontSize: 12)),
          ]),
          const SizedBox(height: 10),
          if (widget.guests.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 18),
              child: Text('مفيش ضيف على المسرح — ضيف حد الأول',
                  key: ValueKey('live_battle_no_guests'),
                  style: TextStyle(color: Colors.white70, fontSize: 13)),
            )
          else
            for (final g in widget.guests)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: InkWell(
                  key: ValueKey('live_battle_pick_${g.uid}'),
                  onTap: () => setState(() => _picked = g.uid),
                  borderRadius: BorderRadius.circular(14),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: _picked == g.uid
                          ? const Color(0xFFFF3B6B).withValues(alpha: 0.18)
                          : Colors.white.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                          color: _picked == g.uid
                              ? const Color(0xFFFF3B6B)
                              : Colors.white.withValues(alpha: 0.12)),
                    ),
                    child: Row(children: [
                      CircleAvatar(
                        radius: 14,
                        backgroundColor: Colors.white24,
                        backgroundImage:
                            g.picture.isEmpty ? null : NetworkImage(g.picture),
                        child: g.picture.isEmpty
                            ? Text(g.name.isEmpty ? '?' : g.name.characters.first,
                                style: const TextStyle(color: Colors.white, fontSize: 12))
                            : null,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(g.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w600)),
                      ),
                      if (_picked == g.uid)
                        const Icon(Icons.check_circle, color: Color(0xFFFF3B6B), size: 18),
                    ]),
                  ),
                ),
              ),
          const SizedBox(height: 6),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              key: const ValueKey('live_battle_start_confirm'),
              onPressed: _picked.isEmpty ? null : () => Navigator.of(context).pop(_picked),
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFFF3B6B),
                disabledBackgroundColor: Colors.white12,
                padding: const EdgeInsets.symmetric(vertical: 13),
              ),
              child: const Text('ابعت الدعوة'),
            ),
          ),
        ]),
      ),
    );
  }
}
