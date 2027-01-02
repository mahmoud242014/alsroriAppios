import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/widgets/live_battle_start_sheet.dart';

Widget host(List<BattleGuest> guests, {ValueChanged<String>? onPicked}) => MaterialApp(
      theme: ThemeData.dark(),
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          body: Builder(builder: (context) {
            return Center(
              child: ElevatedButton(
                key: const ValueKey('open'),
                onPressed: () async {
                  final picked = await showModalBottomSheet<String>(
                    context: context,
                    backgroundColor: const Color(0xFF14161A),
                    builder: (_) => LiveBattleStartSheet(guests: guests),
                  );
                  if (picked != null) onPicked?.call(picked);
                },
                child: const Text('open'),
              ),
            );
          }),
        ),
      ),
    );

void main() {
  testWidgets('the host picks a guest and the sheet answers with his uid', (t) async {
    String? picked;
    await t.pumpWidget(host(const [
      BattleGuest(uid: '226', name: 'Test Guest'),
      BattleGuest(uid: '227', name: 'Test Guest Two'),
    ], onPicked: (v) => picked = v));
    await t.tap(find.byKey(const ValueKey('open')));
    await t.pumpAndSettle();

    /* nothing is chosen yet, so the invitation cannot go */
    final start = t.widget<FilledButton>(find.byKey(const ValueKey('live_battle_start_confirm')));
    expect(start.onPressed, isNull);

    await t.tap(find.byKey(const ValueKey('live_battle_pick_227')));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('live_battle_start_confirm')));
    await t.pumpAndSettle();
    expect(picked, '227');
  });

  testWidgets('a room with no guest says so instead of offering an empty list', (t) async {
    await t.pumpWidget(host(const []));
    await t.tap(find.byKey(const ValueKey('open')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('live_battle_no_guests')), findsOneWidget);
    final start = t.widget<FilledButton>(find.byKey(const ValueKey('live_battle_start_confirm')));
    expect(start.onPressed, isNull);
  });
}
