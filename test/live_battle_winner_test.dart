import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/live_battle_api.dart';
import 'package:alsrori_app/widgets/live_battle_bar.dart';

import 'support/app_fonts.dart';

/* The site leaves a finished round at `done` with no end time, so the winner is announced on the
   phone's own clock: the bar draws the winner and a way to close it, and the room gives it eight
   seconds. A bar that vanished the moment the round ended is the announcement the owner asked for
   and never saw. */
void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIconFont();
  });

  LiveBattle finished({String winner = 'a'}) => LiveBattle.from({
        'id': 9,
        'state': 'done',
        'winner': winner,
        'score_a': 130,
        'score_b': 90,
        'a': {'user_id': '194', 'name': 'Test Host', 'score': 130},
        'b': {'user_id': '502', 'name': 'Test Member Two', 'score': 90},
      })!;

  testWidgets('a finished round names its winner and can be closed', (t) async {
    var closed = false;
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        backgroundColor: Colors.black,
        body: Center(
          child: LiveBattleBar(
            battle: finished(),
            onClose: () => closed = true,
          ),
        ),
      ),
    ));
    await t.pump();

    expect(find.byKey(const ValueKey('live_battle_winner')), findsOneWidget);
    final line = t.widget<Text>(find.byKey(const ValueKey('live_battle_winner'))).data ?? '';
    expect(line, contains('Test Host'));
    expect(line, contains('130'));
    await t.tap(find.byKey(const ValueKey('live_battle_close')));
    await t.pump();
    expect(closed, isTrue);
  });

  testWidgets('a draw is a draw, not a winner picked from the two', (t) async {
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        backgroundColor: Colors.black,
        body: Center(child: LiveBattleBar(battle: finished(winner: 'draw'))),
      ),
    ));
    await t.pump();
    expect(t.widget<Text>(find.byKey(const ValueKey('live_battle_winner'))).data, 'تعادل');
  });

  test('the strip is tall enough for the winner line', () {
    expect(LiveBattleBar.heightFor(finished()), greaterThan(LiveBattleBar.height));
    expect(LiveBattleBar.heightFor(LiveBattle.from({'id': 9, 'state': 'live'})!),
        LiveBattleBar.height);
  });
}
