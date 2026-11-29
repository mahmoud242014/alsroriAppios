import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/widgets/post_engagement.dart';

Future<void> pump(WidgetTester t, Map c, int total,
        {double w = 320, TextDirection d = TextDirection.ltr}) =>
    t.pumpWidget(MaterialApp(
        home: Directionality(
            textDirection: d,
            child: Scaffold(
                body: SizedBox(
                    width: w,
                    child: Row(children: [
                      CommentReactionSummary(comment: c, total: total)
                    ]))))));

void main() {
  test(
      'types are read from the site fields, most used first, zero and junk ignored',
      () {
    final r = commentReactionTypes({
      'reaction_like_count': '2',
      'reaction_love_count': 5,
      'reaction_haha_count': 'x',
      'reaction_sad_count': 0
    });
    expect(r.map((e) => e.key).toList(), ['love', 'like']);
    expect(commentReactionTypes({}), isEmpty);
  });

  testWidgets('shows at most three pictures and the total', (t) async {
    await pump(
        t,
        {
          'reaction_like_count': 1,
          'reaction_love_count': 4,
          'reaction_haha_count': 3,
          'reaction_wow_count': 2
        },
        10);
    await t.pump();
    expect(find.byKey(const ValueKey('crs-icon-love')), findsOneWidget);
    expect(find.byKey(const ValueKey('crs-icon-haha')), findsOneWidget);
    expect(find.byKey(const ValueKey('crs-icon-wow')), findsOneWidget);
    expect(find.byKey(const ValueKey('crs-icon-like')), findsNothing);
    expect(find.text('10'), findsOneWidget);
  });

  testWidgets(
      'no per-type fields: Like picture and total only, RTL at 320 does not overflow',
      (t) async {
    await pump(t, {}, 3, d: TextDirection.rtl);
    await t.pump();
    expect(find.byKey(const ValueKey('crs-icon-like')), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
