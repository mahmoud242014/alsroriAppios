import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/widgets/feed_greeting.dart';

Widget wrap(Widget child) => MaterialApp(home: Scaffold(body: child));

void main() {
  test('the greeting word follows the hour', () {
    expect(greetingWord(0), 'Good Morning');
    expect(greetingWord(11), 'Good Morning');
    expect(greetingWord(12), 'Good Afternoon');
    expect(greetingWord(16), 'Good Afternoon');
    expect(greetingWord(17), 'Good Evening');
    expect(greetingWord(23), 'Good Evening');
  });

  testWidgets('it greets by name with the blessing under it', (t) async {
    await t.pumpWidget(wrap(
        FeedGreeting(name: 'Mahmoud Ali', now: DateTime(2026, 12, 5, 15))));
    expect(find.text('Good Afternoon, Mahmoud Ali'), findsOneWidget);
    expect(find.byKey(const Key('feed_greeting_blessing')), findsOneWidget);
  });

  testWidgets('an unknown name greets without a trailing comma', (t) async {
    await t.pumpWidget(
        wrap(FeedGreeting(name: '  ', now: DateTime(2026, 12, 5, 9))));
    expect(find.text('Good Morning'), findsOneWidget);
    final line = t.widget<Text>(find.byKey(const Key('feed_greeting')));
    expect(line.data, 'Good Morning');
  });
}
