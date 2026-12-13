import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/main/main_screen.dart';

/// He could not find live anywhere: not in the app, not in settings, not in the floating menu. The
/// menu is the bar he uses for everything, so the door is in it now, and it is the loudest thing on
/// the bar rather than another grey outline.
void main() {
  testWidgets('the floating bar carries a live button that opens the live section', (tester) async {
    DockItem? tapped;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: FloatingDock(
          activeIndex: 0,
          onSelect: (item) => tapped = item,
          avatarUrl: null,
          messagesCounter: '0',
          notificationsCounter: '1',
        ),
      ),
    ));
    await tester.pump();

    expect(find.byKey(const ValueKey('dock-live')), findsOneWidget,
        reason: 'the way in has to be in the bar he already uses');
    await tester.tap(find.byKey(const ValueKey('dock-live')));
    await tester.pump();
    expect(tapped, DockItem.live);
  });

  testWidgets('the live button is drawn as its own filled control, not a bare outline', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: FloatingDock(
          activeIndex: 0,
          onSelect: (_) {},
          avatarUrl: null,
          messagesCounter: '0',
          notificationsCounter: '0',
        ),
      ),
    ));
    await tester.pump();
    final live = tester.widget<AnimatedContainer>(
      find.descendant(of: find.byKey(const ValueKey('dock-live')), matching: find.byType(AnimatedContainer)),
    );
    final decoration = live.decoration! as BoxDecoration;
    expect(decoration.shape, BoxShape.circle);
    expect(decoration.color, const Color(0xFFE0245E));
  });
}
